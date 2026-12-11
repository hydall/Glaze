import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/lorebook.dart';
import '../../../core/state/lorebook_embedding_provider.dart';
import '../../../core/state/lorebook_provider.dart';
import 'lorebook_settings_card.dart';

/// The card over a lorebook's entries that opens the book's own settings, the
/// way the global settings card opens the global ones on the lorebook list.
///
/// It says whether the book follows the global settings or has its own, and
/// shows the values that decide most of its scan: vector search, scan depth
/// and the entry cap (the global values while the book has none of its own).
class LorebookBookSettingsCard extends ConsumerWidget {
  final LorebookSettings? settings;
  final VoidCallback? onTap;

  const LorebookBookSettingsCard({
    super.key,
    required this.settings,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final global = ref.watch(lorebookSettingsProvider);
    final configured = ref.watch(embeddingConfiguredProvider);
    final s = settings;
    final vectors =
        configured &&
        (s?.vectorSearchEnabled ?? global.searchType != 'keyword');
    return LorebookSettingsCardFrame(
      title: 'title_lorebook_settings'.tr(),
      hint: s == null
          ? 'lorebook_book_card_global'.tr()
          : 'lorebook_book_card_custom'.tr(),
      icon: Icons.menu_book_rounded,
      stats: [
        ('lorebook_stat_vectors'.tr(), (vectors ? 'on' : 'off').tr()),
        ('lorebook_stat_depth'.tr(), '${s?.scanDepth ?? global.scanDepth}'),
        (
          'lorebook_stat_max'.tr(),
          '${s?.maxInjectedEntries ?? global.maxInjectedEntries}',
        ),
      ],
      onTap: onTap,
    );
  }
}
