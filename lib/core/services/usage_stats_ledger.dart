import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// Usage counters of one device: seconds spent per character and successful
/// generations per model.
class UsageCounters {
  final Map<String, int> chatTime;
  final Map<String, int> modelUsage;

  const UsageCounters({
    this.chatTime = const <String, int>{},
    this.modelUsage = const <String, int>{},
  });

  bool get isEmpty => chatTime.isEmpty && modelUsage.isEmpty;

  /// Per-key maximum. Counters only ever grow, so the larger value of two
  /// copies of the same device's counter is the newer one.
  UsageCounters maxWith(UsageCounters other) => UsageCounters(
    chatTime: _maxMaps(chatTime, other.chatTime),
    modelUsage: _maxMaps(modelUsage, other.modelUsage),
  );

  /// Keys sorted, so the same counters always encode to the same JSON (and
  /// therefore the same sync hash) whatever order they were recorded in.
  Map<String, dynamic> toJson() => {
    'chatTime': _sorted(chatTime),
    'modelUsage': _sorted(modelUsage),
  };

  static UsageCounters fromJson(Object? raw) {
    if (raw is! Map) return const UsageCounters();
    return UsageCounters(
      chatTime: _decodeCounts(raw['chatTime']),
      modelUsage: _decodeCounts(raw['modelUsage']),
    );
  }

  static Map<String, int> _maxMaps(Map<String, int> a, Map<String, int> b) {
    final out = Map<String, int>.from(a);
    b.forEach((key, value) {
      final current = out[key];
      if (current == null || value > current) out[key] = value;
    });
    return out;
  }

  static Map<String, int> _sorted(Map<String, int> map) {
    final keys = map.keys.toList()..sort();
    return {for (final key in keys) key: map[key]!};
  }
}

/// Usage statistics that outlive the device they were counted on.
///
/// The stats sheet's "time spent" and "Top Models" figures are counters kept
/// in SharedPreferences. Each device counts only its own usage there; cloud
/// sync carries every device's counters in one `usage_stats` entry, and the
/// counters of the other devices are cached locally under [otherDevicesKey].
/// A total is this device's counter plus every other device's.
///
/// Keeping a slot per device (rather than one shared total) is what makes the
/// merge safe: two devices that both chatted since the last sync add up
/// instead of one overwriting the other, and merging the same cloud copy twice
/// changes nothing. A reinstall starts a new slot and finds the old one, with
/// its counts, in the cloud.
class UsageStatsLedger {
  UsageStatsLedger._();

  /// Seconds spent in chats with a character: `chat_time_<charId>`.
  static const chatTimePrefix = 'chat_time_';

  /// Generations per model, as a JSON map (written by `ModelUsageService`).
  static const modelUsageKey = 'model_usage_counts';

  static const deviceIdKey = 'usage_stats_device_id';
  static const otherDevicesKey = 'usage_stats_other_devices';

  /// Marks a cloud payload as usage stats.
  static const payloadMarker = '__usageStats';

  static Future<String> deviceId(SharedPreferences prefs) async {
    final existing = prefs.getString(deviceIdKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final random = Random.secure();
    final id = [
      DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      for (var i = 0; i < 4; i++) random.nextInt(1 << 32).toRadixString(36),
    ].join('-');
    await prefs.setString(deviceIdKey, id);
    return id;
  }

  /// This device's own counters.
  static UsageCounters ownCounters(SharedPreferences prefs) {
    final chatTime = <String, int>{};
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(chatTimePrefix)) continue;
      final value = prefs.get(key);
      if (value is int && value > 0) {
        chatTime[key.substring(chatTimePrefix.length)] = value;
      }
    }
    return UsageCounters(
      chatTime: chatTime,
      modelUsage: decodeModelUsage(prefs.getString(modelUsageKey)),
    );
  }

  /// The other devices' counters, as last seen in the cloud.
  static Map<String, UsageCounters> otherDevices(SharedPreferences prefs) {
    final raw = prefs.getString(otherDevicesKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final entry in decoded.entries)
          entry.key.toString(): UsageCounters.fromJson(entry.value),
      };
    } catch (_) {
      return {};
    }
  }

  /// Seconds spent per character, summed over every device.
  static Future<Map<String, int>> chatTimeTotals(
    SharedPreferences prefs,
  ) async => _sum(await _allDevices(prefs), (c) => c.chatTime);

  /// Generations per model, summed over every device.
  static Future<Map<String, int>> modelUsageTotals(
    SharedPreferences prefs,
  ) async => _sum(await _allDevices(prefs), (c) => c.modelUsage);

  /// The cloud payload: every device's counters, this one's included.
  static Future<Map<String, dynamic>> payload(SharedPreferences prefs) async {
    final devices = await _allDevices(prefs);
    final ids = devices.keys.toList()..sort();
    return {
      payloadMarker: true,
      'devices': {
        for (final id in ids)
          if (!devices[id]!.isEmpty) id: devices[id]!.toJson(),
      },
    };
  }

  /// Folds a cloud payload into the local counters. Never lowers a count.
  ///
  /// This device's own slot in the cloud can be ahead of the local counters
  /// only when the local ones were rolled back (a backup restored over them);
  /// those then move up to the cloud values.
  static Future<void> merge(
    SharedPreferences prefs,
    Map<String, dynamic> data,
  ) async {
    final devices = data['devices'];
    if (devices is! Map) return;
    final ownId = await deviceId(prefs);
    final others = otherDevices(prefs);
    var othersChanged = false;
    for (final entry in devices.entries) {
      final id = entry.key.toString();
      final cloud = UsageCounters.fromJson(entry.value);
      if (id == ownId) {
        await _raiseOwnCounters(prefs, cloud);
        continue;
      }
      final current = others[id];
      final merged = current == null ? cloud : current.maxWith(cloud);
      if (current == null ||
          jsonEncode(merged.toJson()) != jsonEncode(current.toJson())) {
        others[id] = merged;
        othersChanged = true;
      }
    }
    if (othersChanged) {
      final ids = others.keys.toList()..sort();
      await prefs.setString(
        otherDevicesKey,
        jsonEncode({for (final id in ids) id: others[id]!.toJson()}),
      );
    }
  }

  static Map<String, int> decodeModelUsage(String? raw) {
    if (raw == null || raw.isEmpty) return <String, int>{};
    try {
      return _decodeCounts(jsonDecode(raw));
    } catch (_) {
      // Corrupt value — treat as empty rather than crashing the stats sheet.
      return <String, int>{};
    }
  }

  static Future<Map<String, UsageCounters>> _allDevices(
    SharedPreferences prefs,
  ) async {
    final ownId = await deviceId(prefs);
    return {...otherDevices(prefs), ownId: ownCounters(prefs)};
  }

  static Future<void> _raiseOwnCounters(
    SharedPreferences prefs,
    UsageCounters cloud,
  ) async {
    for (final entry in cloud.chatTime.entries) {
      final key = '$chatTimePrefix${entry.key}';
      final local = prefs.getInt(key) ?? 0;
      if (entry.value > local) await prefs.setInt(key, entry.value);
    }
    final localModels = decodeModelUsage(prefs.getString(modelUsageKey));
    final merged = UsageCounters(
      modelUsage: localModels,
    ).maxWith(UsageCounters(modelUsage: cloud.modelUsage)).modelUsage;
    if (jsonEncode(merged) != jsonEncode(localModels)) {
      await prefs.setString(modelUsageKey, jsonEncode(merged));
    }
  }

  static Map<String, int> _sum(
    Map<String, UsageCounters> devices,
    Map<String, int> Function(UsageCounters) pick,
  ) {
    final out = <String, int>{};
    for (final counters in devices.values) {
      pick(counters).forEach((key, value) {
        out[key] = (out[key] ?? 0) + value;
      });
    }
    return out;
  }
}

Map<String, int> _decodeCounts(Object? raw) {
  if (raw is! Map) return <String, int>{};
  return {
    for (final entry in raw.entries)
      if (entry.value is num && (entry.value as num) > 0)
        entry.key.toString(): (entry.value as num).toInt(),
  };
}
