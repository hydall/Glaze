import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:glaze_flutter/core/services/model_usage_service.dart';
import 'package:glaze_flutter/core/services/usage_stats_ledger.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _cloud(Map<String, Map<String, dynamic>> devices) => {
  UsageStatsLedger.payloadMarker: true,
  'devices': devices,
};

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the payload carries this device\'s own counters', () async {
    SharedPreferences.setMockInitialValues({
      UsageStatsLedger.deviceIdKey: 'me',
      'chat_time_alice': 120,
      'chat_time_bob': 30,
      UsageStatsLedger.modelUsageKey: jsonEncode({'gpt': 3}),
      'unrelated': 5,
    });
    final prefs = await SharedPreferences.getInstance();

    final payload = await UsageStatsLedger.payload(prefs);

    expect(payload['devices'], {
      'me': {
        'chatTime': {'alice': 120, 'bob': 30},
        'modelUsage': {'gpt': 3},
      },
    });
  });

  test('a device id is created once and then kept', () async {
    final prefs = await SharedPreferences.getInstance();
    final first = await UsageStatsLedger.deviceId(prefs);
    expect(first, isNotEmpty);
    expect(await UsageStatsLedger.deviceId(prefs), first);
  });

  test('totals add the other devices to this one', () async {
    SharedPreferences.setMockInitialValues({
      UsageStatsLedger.deviceIdKey: 'me',
      'chat_time_alice': 100,
      UsageStatsLedger.modelUsageKey: jsonEncode({'gpt': 2}),
    });
    final prefs = await SharedPreferences.getInstance();

    await UsageStatsLedger.merge(
      prefs,
      _cloud({
        'phone': {
          'chatTime': {'alice': 50, 'bob': 10},
          'modelUsage': {'gpt': 1, 'claude': 4},
        },
      }),
    );

    expect(await UsageStatsLedger.chatTimeTotals(prefs), {
      'alice': 150,
      'bob': 10,
    });
    expect(await ModelUsageService().getUsageCounts(), {'gpt': 3, 'claude': 4});
    // This device's own counters stay its own.
    expect(prefs.getInt('chat_time_alice'), 100);
  });

  test('merging the same or an older cloud copy changes nothing', () async {
    SharedPreferences.setMockInitialValues({
      UsageStatsLedger.deviceIdKey: 'me',
    });
    final prefs = await SharedPreferences.getInstance();
    final newer = _cloud({
      'phone': {
        'chatTime': {'alice': 50},
      },
    });
    final older = _cloud({
      'phone': {
        'chatTime': {'alice': 20},
      },
    });

    await UsageStatsLedger.merge(prefs, newer);
    await UsageStatsLedger.merge(prefs, newer);
    await UsageStatsLedger.merge(prefs, older);

    expect(await UsageStatsLedger.chatTimeTotals(prefs), {'alice': 50});
  });

  test(
    'own counters rise to the cloud copy after a rollback, never fall',
    () async {
      SharedPreferences.setMockInitialValues({
        UsageStatsLedger.deviceIdKey: 'me',
        'chat_time_alice': 40,
        'chat_time_bob': 500,
        UsageStatsLedger.modelUsageKey: jsonEncode({'gpt': 1}),
      });
      final prefs = await SharedPreferences.getInstance();

      await UsageStatsLedger.merge(
        prefs,
        _cloud({
          'me': {
            'chatTime': {'alice': 90, 'bob': 100},
            'modelUsage': {'gpt': 6},
          },
        }),
      );

      expect(prefs.getInt('chat_time_alice'), 90);
      expect(prefs.getInt('chat_time_bob'), 500);
      expect(
        UsageStatsLedger.decodeModelUsage(
          prefs.getString(UsageStatsLedger.modelUsageKey),
        ),
        {'gpt': 6},
      );
      // Not double-counted as another device.
      expect(UsageStatsLedger.otherDevices(prefs), isEmpty);
    },
  );

  test('a payload with keys in another order hashes the same', () async {
    SharedPreferences.setMockInitialValues({
      UsageStatsLedger.deviceIdKey: 'me',
      'chat_time_b': 1,
      'chat_time_a': 2,
    });
    final a = jsonEncode(
      await UsageStatsLedger.payload(await SharedPreferences.getInstance()),
    );
    SharedPreferences.setMockInitialValues({
      'chat_time_a': 2,
      UsageStatsLedger.deviceIdKey: 'me',
      'chat_time_b': 1,
    });
    final b = jsonEncode(
      await UsageStatsLedger.payload(await SharedPreferences.getInstance()),
    );
    expect(a, b);
  });
}
