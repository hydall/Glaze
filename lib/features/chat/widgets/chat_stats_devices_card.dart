import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../core/services/usage_stats_ledger.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/utils/time_formatter.dart';

/// Per-device split of the General tab's time and generations.
///
/// Callers show it only when the synced data holds more than one device —
/// with a single device it would just repeat the totals above it.
class ChatStatsDevicesCard extends StatelessWidget {
  final List<DeviceUsage> devices;

  const ChatStatsDevicesCard({super.key, required this.devices});

  @override
  Widget build(BuildContext context) {
    final maxSeconds = devices.fold<int>(
      0,
      (max, d) => d.chatSeconds > max ? d.chatSeconds : max,
    );
    final names = _displayNames(devices);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(
              children: [
                Icon(Icons.devices, size: 18, color: context.cs.primary),
                const SizedBox(width: 8),
                Text(
                  'stats_devices'.tr(),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: context.cs.onSurface,
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < devices.length; i++)
            _DeviceRow(
              device: devices[i],
              name: names[i],
              fraction: maxSeconds == 0
                  ? 0
                  : devices[i].chatSeconds / maxSeconds,
            ),
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  /// Unnamed slots (written by an older version) read as "Other device";
  /// repeated names get a running number so two phones stay apart.
  static List<String> _displayNames(List<DeviceUsage> devices) {
    final base = [
      for (final d in devices) d.name ?? 'stats_unknown_device'.tr(),
    ];
    final totals = <String, int>{};
    for (final name in base) {
      totals[name] = (totals[name] ?? 0) + 1;
    }
    final seen = <String, int>{};
    return [
      for (final name in base)
        if (totals[name] == 1)
          name
        else
          '$name ${seen[name] = (seen[name] ?? 0) + 1}',
    ];
  }
}

class _DeviceRow extends StatelessWidget {
  final DeviceUsage device;
  final String name;
  final double fraction;

  const _DeviceRow({
    required this.device,
    required this.name,
    required this.fraction,
  });

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(fontSize: 12, color: context.cs.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: context.cs.onSurface,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatDuration(device.chatSeconds),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: context.cs.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(
                child: Text(
                  device.isThisDevice ? 'stats_this_device'.tr() : '',
                  style: muted,
                ),
              ),
              Text(
                'stats_device_generations'.tr(
                  args: [device.generations.toString()],
                ),
                style: muted,
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: fraction.clamp(0.0, 1.0),
              minHeight: 4,
              backgroundColor: Colors.white.withValues(alpha: 0.06),
              valueColor: AlwaysStoppedAnimation<Color>(context.cs.primary),
            ),
          ),
        ],
      ),
    );
  }
}
