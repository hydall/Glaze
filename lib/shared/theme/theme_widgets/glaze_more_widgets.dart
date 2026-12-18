import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rfw/rfw.dart';

import '../../../features/menu/more_entries.dart';
import '../../../features/menu/search/menu_search_entry.dart';
import '../../../features/menu/search/menu_search_index.dart';
import '../../../features/menu/search/menu_search_results.dart';
import '../../widgets/menu_group.dart';

/// The `glaze` widgets that lay out the More tab from Glaze's own entries
/// ([moreEntries]), so a theme groups and orders them as it likes while each
/// row still opens what Glaze's own row would (glaze_widget_catalog.dart
/// lists them all):
///
/// | Widget | Arguments |
/// |--------|-----------|
/// | `MoreGroup` | `header`, `ids` (entry ids, [kMoreEntryIds]), `details` (`summary`: the live value where a row has one, the default; `hint`: what each row is for; `none`) : a settings group of those entries, in that order; an entry whose feature is off is left out, and a group left empty draws nothing |
/// | `MoreSearch` | `query`, `padding`, `child` : the More search — the entries and every setting — for `query`, best match first, as a list of its own; `child` while `query` is blank |
final Map<String, LocalWidgetBuilder> glazeMoreWidgets = {
  'MoreGroup': (context, source) {
    final count = source.length(['ids']);
    return _MoreGroup(
      header: source.v<String>(['header']),
      ids: [
        for (var i = 0; i < count; i++) ?source.v<String>(['ids', i]),
      ],
      details: source.v<String>(['details']) ?? 'summary',
    );
  },
  'MoreSearch': (context, source) {
    final query = source.v<String>(['query']) ?? '';
    final padding = ArgumentDecoders.edgeInsets(source, ['padding']);
    final idle = source.optionalChild(['child']);
    if (query.trim().isEmpty) return idle ?? const SizedBox.shrink();
    return _MoreSearch(
      query: query,
      padding: padding?.resolve(Directionality.of(context)) ?? EdgeInsets.zero,
    );
  },
};

class _MoreGroup extends ConsumerWidget {
  const _MoreGroup({
    required this.header,
    required this.ids,
    required this.details,
  });

  final String? header;
  final List<String> ids;
  final String details;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final byId = {for (final e in moreEntries(context, ref)) e.id: e};
    final entries = [for (final id in ids) ?byId[id]];
    if (entries.isEmpty) return const SizedBox.shrink();
    return MenuGroup(
      header: header,
      items: [
        for (final entry in entries)
          MenuItem(
            icon: entry.icon,
            iconWidget: entry.iconWidget,
            label: entry.label,
            subtitle: switch (details) {
              'hint' => entry.hint,
              'none' => null,
              _ => entry.summary,
            },
            onTap: () => entry.open(context),
          ),
      ],
    );
  }
}

class _MoreSearch extends ConsumerWidget {
  const _MoreSearch({required this.query, required this.padding});

  final String query;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = moreEntries(context, ref);
    return MenuSearchResults(
      padding: padding,
      results: filterMenuSearchEntries(<MenuSearchEntry>[
        for (final entry in entries) entry.toSearchEntry(),
        ...buildSettingsSearchIndex(),
      ], query),
      onTap: (entry) {
        FocusScope.of(context).unfocus();
        entry.open(context);
      },
    );
  }
}
