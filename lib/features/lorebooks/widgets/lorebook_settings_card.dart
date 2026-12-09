import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/state/lorebook_embedding_provider.dart';
import '../../../core/state/lorebook_provider.dart';
import '../../../shared/shell/desktop/sidebar_sheet_provider.dart';
import '../../../shared/theme/app_colors.dart';
import '../../../shared/theme/ui_scale.dart';
import '../../../shared/widgets/glass_surface.dart';
import '../../../shared/widgets/glaze_list_item.dart';
import '../../../shared/widgets/menu_group.dart';
import 'lorebook_search_type.dart';

/// The card at the top of the lorebook list that opens the global settings.
///
/// It is not a folder and must not read as one: an accent-tinted glass card
/// of its own, saying the settings apply to every lorebook, with the three
/// values that decide most of a scan — search type, scan depth and the entry
/// cap — shown on it so they can be checked without opening it.
///
/// In a sidebar panel it runs flat and edge to edge like the rows under it,
/// set apart by its accent fill and the bar down its edge.
class LorebookSettingsCard extends ConsumerWidget implements GlazeFullBleed {
  final VoidCallback? onTap;

  const LorebookSettingsCard({super.key, required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(lorebookSettingsProvider);
    // Without an embedding connection a stored vector mode runs as keys, so
    // the card says what actually happens.
    final configured = ref.watch(embeddingConfiguredProvider);
    final type = configured ? s.searchType : 'keyword';
    final primary = context.cs.primary;

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: primary.withValues(alpha: 0.18),
                borderRadius: context.glazeBorderRadius(10),
              ),
              child: Icon(Icons.tune_rounded, size: 20, color: primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'section_global_settings'.tr(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: context.cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'lorebook_settings_card_hint'.tr(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: context.cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 22, color: primary),
          ],
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.only(right: 4),
          child: Row(
            children: [
              Expanded(
                child: _Stat(
                  label: 'lorebook_stat_search'.tr(),
                  value: lorebookSearchTypeLabel(type),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Stat(
                  label: 'lorebook_stat_depth'.tr(),
                  value: '${s.scanDepth}',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _Stat(
                  label: 'lorebook_stat_max'.tr(),
                  value: '${s.maxInjectedEntries}',
                ),
              ),
            ],
          ),
        ),
      ],
    );

    if (inSidebarPanel(context)) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Semantics(
          button: true,
          child: FlatGroupSurface(
            color: primary.withValues(alpha: 0.10),
            accent: primary,
            child: InkWell(
              mouseCursor: SystemMouseCursors.click,
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                child: body,
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        button: true,
        child: GlassSurface(
          borderRadius: context.glazeBorderRadius(16),
          tint: primary.withValues(alpha: 0.10),
          border: Border.all(color: primary.withValues(alpha: 0.40)),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
            child: body,
          ),
        ),
      ),
    );
  }
}

/// One value on the card: a small caption over the setting's current value.
class _Stat extends StatelessWidget {
  final String label;
  final String value;

  const _Stat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: context.cs.surface.withValues(alpha: 0.35),
        borderRadius: context.glazeBorderRadius(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: context.cs.onSurfaceVariant),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: context.cs.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}
