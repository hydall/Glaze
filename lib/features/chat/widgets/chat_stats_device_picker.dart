import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../core/services/usage_stats_ledger.dart';
import '../../../shared/theme/app_colors.dart';

/// "Overall / per device" switch above the General tab's hero.
///
/// Styled like the Chat and Character tabs' pickers. Callers show it only when
/// the synced data holds more than one device. [selectedId] is null for
/// Overall.
class ChatStatsDevicePicker extends StatefulWidget {
  final List<DeviceUsage> devices;
  final String? selectedId;
  final ValueChanged<String?> onChanged;

  const ChatStatsDevicePicker({
    super.key,
    required this.devices,
    required this.selectedId,
    required this.onChanged,
  });

  /// Unnamed slots (written by an older version) read as "Other device";
  /// repeated names get a running number so two phones stay apart.
  static List<String> displayNames(List<DeviceUsage> devices) {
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

  @override
  State<ChatStatsDevicePicker> createState() => _ChatStatsDevicePickerState();
}

class _ChatStatsDevicePickerState extends State<ChatStatsDevicePicker> {
  bool _open = false;

  void _pick(String? id) {
    setState(() => _open = false);
    if (id != widget.selectedId) widget.onChanged(id);
  }

  @override
  Widget build(BuildContext context) {
    final names = ChatStatsDevicePicker.displayNames(widget.devices);
    final index = widget.devices.indexWhere((d) => d.id == widget.selectedId);
    final selected = index < 0 ? null : widget.devices[index];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => setState(() => _open = !_open),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  _DeviceBadge(device: selected),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Label(
                      title: selected == null
                          ? 'stats_devices_overall'.tr()
                          : names[index],
                      subtitle: selected?.isThisDevice == true
                          ? 'stats_this_device'.tr()
                          : null,
                    ),
                  ),
                  Icon(
                    _open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                    color: context.cs.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedCrossFade(
          firstChild: const SizedBox(height: 0, width: double.infinity),
          secondChild: Container(
            margin: const EdgeInsets.only(top: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF282828).withValues(alpha: 0.9),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              borderRadius: BorderRadius.circular(14),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Column(
                children: [
                  _Option(
                    device: null,
                    title: 'stats_devices_overall'.tr(),
                    active: selected == null,
                    onTap: () => _pick(null),
                  ),
                  for (var i = 0; i < widget.devices.length; i++) ...[
                    Container(
                      height: 0.5,
                      color: Colors.white.withValues(alpha: 0.06),
                    ),
                    _Option(
                      device: widget.devices[i],
                      title: names[i],
                      subtitle: widget.devices[i].isThisDevice
                          ? 'stats_this_device'.tr()
                          : null,
                      active: widget.devices[i].id == widget.selectedId,
                      onTap: () => _pick(widget.devices[i].id),
                    ),
                  ],
                ],
              ),
            ),
          ),
          crossFadeState: _open
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          duration: const Duration(milliseconds: 200),
        ),
      ],
    );
  }
}

class _Option extends StatelessWidget {
  final DeviceUsage? device;
  final String title;
  final String? subtitle;
  final bool active;
  final VoidCallback onTap;

  const _Option({
    required this.device,
    required this.title,
    this.subtitle,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      mouseCursor: SystemMouseCursors.click,
      onTap: onTap,
      child: Container(
        color: active
            ? context.cs.primary.withValues(alpha: 0.08)
            : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            _DeviceBadge(device: device, size: 32),
            const SizedBox(width: 10),
            Expanded(
              child: _Label(title: title, subtitle: subtitle),
            ),
            if (active) Icon(Icons.check, color: context.cs.primary, size: 20),
          ],
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  final String title;
  final String? subtitle;

  const _Label({required this.title, this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: context.cs.onSurface,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (subtitle != null)
          Text(
            subtitle!,
            style: TextStyle(fontSize: 12, color: context.cs.onSurfaceVariant),
          ),
      ],
    );
  }
}

/// Round icon: a globe for Overall, otherwise a phone or a computer.
class _DeviceBadge extends StatelessWidget {
  final DeviceUsage? device;
  final double size;

  const _DeviceBadge({required this.device, this.size = 36});

  @override
  Widget build(BuildContext context) {
    final name = device?.name ?? '';
    final icon = device == null
        ? Icons.public
        : (name.startsWith('Android') || name.startsWith('iOS'))
        ? Icons.smartphone
        : name.isEmpty
        ? Icons.devices_other
        : Icons.computer;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: context.cs.primary.withValues(alpha: 0.18),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: size * 0.5, color: context.cs.primary),
    );
  }
}
