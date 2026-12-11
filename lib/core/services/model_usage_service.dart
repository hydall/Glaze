import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'usage_stats_ledger.dart';

/// Tracks how many successful chat generations the user has run per model.
///
/// Feeds the "Top Models" block in the global (General) statistics. Persisted
/// as a single JSON map `{model: count}` in SharedPreferences so it survives
/// restarts without a schema/migration. That map holds this device's own
/// count; cloud sync carries it to other devices (see [UsageStatsLedger]).
/// Writes are serialized through an internal chain so two near-simultaneous
/// generations can't clobber each other's read-modify-write.
class ModelUsageService {
  static const String prefsKey = UsageStatsLedger.modelUsageKey;

  Future<void> _writeChain = Future<void>.value();

  /// Increment the usage counter for [model] by one. No-op for blank models.
  Future<void> recordModelUse(String model) {
    final trimmed = model.trim();
    if (trimmed.isEmpty) return Future<void>.value();
    _writeChain = _writeChain.then((_) => _increment(trimmed));
    return _writeChain;
  }

  Future<void> _increment(String model) async {
    final prefs = await SharedPreferences.getInstance();
    final counts = UsageStatsLedger.decodeModelUsage(prefs.getString(prefsKey));
    counts[model] = (counts[model] ?? 0) + 1;
    await prefs.setString(prefsKey, jsonEncode(counts));
  }

  /// Recorded model usage counts, summed over every synced device, unsorted.
  /// Empty when nothing tracked yet.
  Future<Map<String, int>> getUsageCounts() async {
    final prefs = await SharedPreferences.getInstance();
    return UsageStatsLedger.modelUsageTotals(prefs);
  }
}

final modelUsageServiceProvider = Provider<ModelUsageService>(
  (ref) => ModelUsageService(),
);
