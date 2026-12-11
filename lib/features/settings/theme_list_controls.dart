import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../shared/theme/theme_preset.dart';
import '../../shared/widgets/filter_sheet.dart';

/// The theme types a filter can narrow the list to, as the editor's
/// "Theme Type" picker names them.
const List<String> themeFilterModes = [
  kThemeModeDark,
  kThemeModeLight,
  kThemeModeSystem,
];

String themeModeLabel(String mode) => switch (mode) {
  kThemeModeLight => 'theme_light'.tr(),
  kThemeModeSystem => 'theme_kind_device'.tr(),
  _ => 'theme_dark'.tr(),
};

/// What the filter sheet narrows the theme list to.
///
/// Theme types are alternatives: a theme shows when its type is any of
/// [modes] (none set = every type). Each feature flag is a requirement the
/// theme must meet.
class ThemeListFilters {
  final Set<String> modes;
  final bool customLayout;
  final bool backgroundImage;
  final bool customFont;

  const ThemeListFilters({
    this.modes = const {},
    this.customLayout = false,
    this.backgroundImage = false,
    this.customFont = false,
  });

  int get activeCount =>
      modes.length +
      (customLayout ? 1 : 0) +
      (backgroundImage ? 1 : 0) +
      (customFont ? 1 : 0);

  bool get isActive => activeCount > 0;

  bool matches(ThemePreset preset) {
    if (modes.isNotEmpty && !modes.contains(preset.themeMode)) return false;
    if (customLayout && !preset.hasCustomLayout) return false;
    if (backgroundImage && !preset.hasBgImage) return false;
    if (customFont && !(preset.hasCustomFont || preset.hasChatFont)) {
      return false;
    }
    return true;
  }
}

/// Filters for the theme list on the shared [FilterSheet], applied when the
/// sheet closes (the pattern of the Lorebooks and Regex lists).
class ThemeFilterSheet extends StatefulWidget {
  final ThemeListFilters filters;
  final ValueChanged<ThemeListFilters> onApply;

  const ThemeFilterSheet({
    super.key,
    required this.filters,
    required this.onApply,
  });

  @override
  State<ThemeFilterSheet> createState() => _ThemeFilterSheetState();
}

class _ThemeFilterSheetState extends State<ThemeFilterSheet> {
  late Set<String> _modes = {...widget.filters.modes};
  late bool _customLayout = widget.filters.customLayout;
  late bool _backgroundImage = widget.filters.backgroundImage;
  late bool _customFont = widget.filters.customFont;

  @override
  void dispose() {
    final apply = widget.onApply;
    final result = ThemeListFilters(
      modes: _modes,
      customLayout: _customLayout,
      backgroundImage: _backgroundImage,
      customFont: _customFont,
    );
    Future.microtask(() => apply(result));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FilterSheet(
      title: 'catalog_filters'.tr(),
      fitContent: true,
      sections: [
        FilterGroupSection(
          title: 'theme_kind'.tr(),
          rows: [
            for (final mode in themeFilterModes)
              FilterToggleSection(
                label: themeModeLabel(mode),
                value: _modes.contains(mode),
                onChanged: (v) => setState(() {
                  _modes = {..._modes};
                  v ? _modes.add(mode) : _modes.remove(mode);
                }),
              ),
          ],
        ),
        FilterGroupSection(
          title: 'theme_filter_features'.tr(),
          rows: [
            FilterToggleSection(
              label: 'theme_filter_custom_layout'.tr(),
              value: _customLayout,
              onChanged: (v) => setState(() => _customLayout = v),
            ),
            FilterToggleSection(
              label: 'theme_filter_background_image'.tr(),
              value: _backgroundImage,
              onChanged: (v) => setState(() => _backgroundImage = v),
            ),
            FilterToggleSection(
              label: 'theme_filter_custom_font'.tr(),
              value: _customFont,
              onChanged: (v) => setState(() => _customFont = v),
            ),
          ],
        ),
      ],
    );
  }
}
