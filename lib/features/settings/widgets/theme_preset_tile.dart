import 'dart:typed_data';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/theme/app_colors.dart';
import '../../../shared/theme/app_theme.dart';
import '../../../shared/theme/theme_preset.dart';
import '../../../shared/theme/theme_provider.dart';
import '../../../shared/theme/ui_scale.dart';
import '../../../shared/widgets/glass_surface.dart';

/// One theme in the theme list: its background image (or accent dot) under
/// its name, author and the device modes it is set for.
///
/// The row's trailing button is the install "+" for a [catalog] theme, the
/// actions menu for the user's own ([onMenu]), or a selection check while the
/// list is [selecting].
class ThemePresetTile extends ConsumerWidget {
  final ThemePreset preset;
  final ThemePreset activePreset;
  final bool isActive;
  final Uint8List? bgBytes;
  final bool catalog;
  final bool inLightSlot;
  final bool inDarkSlot;
  final bool selecting;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onMenu;
  final VoidCallback? onInstall;

  const ThemePresetTile({
    super.key,
    required this.preset,
    required this.activePreset,
    required this.isActive,
    required this.bgBytes,
    this.catalog = false,
    this.inLightSlot = false,
    this.inDarkSlot = false,
    this.selecting = false,
    this.selected = false,
    this.onTap,
    this.onLongPress,
    this.onMenu,
    this.onInstall,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Material You's stored accent is only a placeholder; show the color the
    // theme really renders with (system dynamic palette / seeded fallback).
    if (preset.isMaterialYou) {
      return DynamicColorBuilder(
        builder: (lightDynamic, darkDynamic) {
          // Built-ins follow the device while the slots do, else stay dark
          // (see ThemeSettings.brightness).
          final theme = ref.read(themeProvider);
          final isDark =
              !theme.followSystem ||
              theme.platformBrightness == Brightness.dark;
          return _buildContent(
            context,
            materialYouAccent(
              lightDynamic: lightDynamic,
              darkDynamic: darkDynamic,
              isDark: isDark,
            ),
          );
        },
      );
    }
    return _buildContent(context, preset.accent);
  }

  Widget _buildContent(BuildContext context, Color accent) {
    final cs = context.cs;
    final bgBytes = this.bgBytes;
    final hasImage = bgBytes != null;

    final sublabelParts = <String>[];
    if (preset.author.isNotEmpty) sublabelParts.add('by ${preset.author}');
    if (isActive) sublabelParts.add('label_active'.tr());
    final sublabel = sublabelParts.join(' • ');

    final borderBase = activePreset.borderParsed ?? cs.onSurface;
    final borderOpacity = activePreset.borderOpacity.clamp(0.0, 1.0);
    final borderWidth = activePreset.borderWidth;
    // Base border is always the active preset's UI Element border. The
    // active-state highlight is painted on top via an `AnimatedContainer`
    // so the transition between presets fades smoothly.
    final baseBorder = Border.all(
      color: borderBase.withValues(alpha: borderOpacity),
      width: borderWidth,
    );
    final highlightWidth = borderWidth < 1 ? 1.0 : borderWidth;

    final tint = activePreset.uiColorParsed ?? cs.surfaceContainerHighest;

    final labelColor = hasImage ? Colors.white : cs.onSurface;
    final sublabelColor = hasImage
        ? Colors.white.withAlpha(178)
        : cs.onSurfaceVariant;
    final textShadows = hasImage
        ? const [
            Shadow(
              color: Color(0xCC000000),
              blurRadius: 3,
              offset: Offset(0, 1),
            ),
          ]
        : null;

    final Widget? trailing;
    if (selecting) {
      trailing = _CircleButton(
        icon: selected
            ? Icons.check_rounded
            : Icons.radio_button_unchecked_rounded,
        filled: selected ? cs.primary : null,
        onTap: onTap,
      );
    } else if (catalog) {
      trailing = _CircleButton(icon: Icons.add_rounded, onTap: onInstall);
    } else if (onMenu != null) {
      trailing = _CircleButton(icon: Icons.more_vert_rounded, onTap: onMenu);
    } else {
      trailing = null;
    }

    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: hasImage ? 160 : 0),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: hasImage ? 16 : 12,
          vertical: hasImage ? 12 : 10,
        ),
        child: Align(
          alignment: hasImage ? Alignment.bottomLeft : Alignment.centerLeft,
          child: Row(
            children: [
              if (!hasImage) ...[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x1A000000),
                        blurRadius: 5,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            preset.name,
                            style: TextStyle(
                              fontSize: hasImage ? 16 : 15,
                              fontWeight: FontWeight.w600,
                              color: labelColor,
                              shadows: textShadows,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        // A theme with its own templates or stylesheets.
                        if (preset.hasCustomLayout) ...[
                          const SizedBox(width: 8),
                          _CssThemeChip(accent: accent, onImage: hasImage),
                        ],
                      ],
                    ),
                    if (sublabel.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        sublabel,
                        style: TextStyle(
                          fontSize: 12,
                          color: sublabelColor,
                          shadows: textShadows,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              // The device modes this theme is set for.
              if (inLightSlot)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Icon(
                    Icons.light_mode_rounded,
                    size: 18,
                    color: labelColor,
                    shadows: textShadows,
                  ),
                ),
              if (inDarkSlot)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Icon(
                    Icons.dark_mode_rounded,
                    size: 18,
                    color: labelColor,
                    shadows: textShadows,
                  ),
                ),
              ?trailing,
            ],
          ),
        ),
      ),
    );

    // GlassSurface scales its own corners; everything drawn beside it has to
    // follow the theme's corner scale the same way.
    final radius = context.glazeBorderRadius(12);
    final Widget base;
    if (hasImage) {
      base = Stack(
        fit: StackFit.expand,
        children: [
          Image.memory(bgBytes, fit: BoxFit.cover, gaplessPlayback: true),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x4D000000), Color(0xCC000000)],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(border: baseBorder, borderRadius: radius),
          ),
        ],
      );
    } else {
      base = GlassSurface(
        borderRadius: BorderRadius.circular(12),
        border: baseBorder,
        tint: tint,
        child: const SizedBox.expand(),
      );
    }

    // A picked row is outlined in the app's accent, an active one in its own.
    final highlightColor = selected ? cs.primary : accent;
    final highlighted = selected || (isActive && !selecting);
    final highlight = AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        color: highlighted
            ? highlightColor.withValues(alpha: 0.2)
            : Colors.transparent,
        borderRadius: radius,
        border: Border.all(
          color: highlighted
              ? highlightColor.withValues(alpha: selected ? 0.9 : 0.5)
              : Colors.transparent,
          width: selected ? highlightWidth + 1 : highlightWidth,
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          children: [
            Positioned.fill(child: IgnorePointer(child: base)),
            Positioned.fill(child: IgnorePointer(child: highlight)),
            Material(
              color: Colors.transparent,
              child: InkWell(
                mouseCursor: SystemMouseCursors.click,
                onTap: onTap,
                onLongPress: onLongPress,
                child: content,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The round dark button at the end of a theme row: readable over any
/// background image.
class _CircleButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;

  /// Fills the circle (a checked selection) instead of the dark glass.
  final Color? filled;

  const _CircleButton({required this.icon, this.onTap, this.filled});

  @override
  Widget build(BuildContext context) {
    final filled = this.filled;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: filled ?? Colors.black.withValues(alpha: 0.5),
            shape: BoxShape.circle,
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.15),
              width: 1,
            ),
          ),
          child: Icon(
            icon,
            size: 18,
            color: filled != null ? context.cs.onPrimary : Colors.white,
          ),
        ),
      ),
    );
  }
}

/// Marks a theme that brings its own layout — templates or stylesheets — in
/// the theme list.
class _CssThemeChip extends StatelessWidget {
  final Color accent;
  final bool onImage;

  const _CssThemeChip({required this.accent, required this.onImage});

  @override
  Widget build(BuildContext context) {
    final fg = onImage ? Colors.white : accent;
    return Tooltip(
      message: 'theme_css_chip_hint'.tr(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: onImage
              ? Colors.black.withValues(alpha: 0.45)
              : accent.withValues(alpha: 0.14),
          borderRadius: context.glazeBorderRadius(6),
          border: Border.all(color: fg.withValues(alpha: 0.45)),
        ),
        child: Text(
          'CSS',
          style: TextStyle(
            fontSize: 10,
            height: 1.2,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
            color: fg,
          ),
        ),
      ),
    );
  }
}
