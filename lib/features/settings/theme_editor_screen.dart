import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/shell/nav_height_provider.dart';
import '../../shared/shell/shell_header_provider.dart';
import '../../shared/theme/app_layout.dart';
import '../../shared/theme/default_chat_settings.dart';
import '../../shared/theme/theme_preset.dart';
import '../../shared/theme/theme_provider.dart';
import '../../shared/theme/theme_settings_schema.dart';
import '../../shared/theme/app_colors.dart';
import '../../shared/theme/ui_scale.dart';
import '../../shared/widgets/glaze_bottom_sheet.dart';
import '../../shared/widgets/glaze_scaffold.dart';
import '../../shared/widgets/glaze_tab_bar.dart';
import '../../shared/widgets/swipe_tab_switcher.dart';
import '../../shared/widgets/tab_slide_switcher.dart';
import '../../shared/widgets/glaze_error_dialog.dart';
import '../../shared/widgets/glass_surface.dart';
import '../../shared/widgets/glaze_text_field.dart';
import '../../shared/widgets/list_controls.dart';
import '../../shared/widgets/menu_group.dart';
import 'app_settings_provider.dart';
import 'theme_preview.dart';
import 'widgets/chat_layout_picker.dart';
import 'widgets/theme_color_picker.dart';
import '../../shared/widgets/glaze_sheet.dart';
import '../../shared/widgets/glaze_slider.dart';
import '../../shared/theme/app_skin.dart';

part 'theme_editor_chat_tab.dart';

// ─── Palette (mirrors Glaze JS PRESET_COLORS / PRESET_UI_COLORS) ──────────────

const _presetColors = [
  '#C42A4A', '#E0555D', '#4BB34B', '#FFA000',
  '#8858C9', '#333333', '#007AFF', '#FF2D55',
  '#FFFFFF', '#000000', '#19191A', '#B0B8C1',
];

const _presetUiColors = [
  '#FFFFFF', '#19191A', '#C42A4A', '#E0555D',
  '#4BB34B', '#FFA000', '#8858C9', '#333333',
];

// ─── Color helpers ────────────────────────────────────────────────────────────

Color _hex(String hex) => parseHexColor(hex);

Future<void> _pickCustomFont(
  BuildContext context,
  void Function(ThemePreset Function(ThemePreset)) onUpdate, {
  required bool isUi,
  required ThemePreset preset,
}) async {
  try {
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['ttf', 'otf', 'woff', 'woff2'],
      dialogTitle: 'theme_select_font'.tr(),
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;
    final bytes = file.bytes ?? (file.path != null ? await File(file.path!).readAsBytes() : null);
    if (bytes == null) return;
    final fontName = file.name.replaceAll(RegExp(r'\.(ttf|otf|woff2?)$', caseSensitive: false), '');
    final dataUri = 'data:font/ttf;base64,${base64Encode(bytes)}';
    if (isUi) {
      onUpdate((p) => p.copyWith(
        uiFontMode: 'custom',
        customFont: dataUri,
        customFontName: fontName,
      ));
    } else {
      onUpdate((p) => p.copyWith(
        chatFontMode: 'custom',
        chatFont: dataUri,
        chatFontName: fontName,
      ));
    }
  } catch (e) {
    if (context.mounted) {
        GlazeErrorDialog.show(context, e, prefix: 'theme_failed_load_font'.tr());
    }
  }
}

// ─── Main screen ──────────────────────────────────────────────────────────────

class ThemeEditorScreen extends ConsumerStatefulWidget {
  const ThemeEditorScreen({super.key});

  @override
  ConsumerState<ThemeEditorScreen> createState() => _ThemeEditorScreenState();
}

class _ThemeEditorScreenState extends ConsumerState<ThemeEditorScreen> {
  int _activeTab = 0;
  Timer? _saveTimer;

  /// The Chat tab's sub-tab, by the id its declaration gives it.
  String? _chatTabId;
  bool _previewOpen = false;

  @override
  void dispose() {
    _saveTimer?.cancel();
    super.dispose();
  }

  ThemePreset get _preset => ref.read(themeProvider).activePreset;

  /// Live-update: apply immediately to state, debounce disk write.
  void _update(ThemePreset Function(ThemePreset) fn) {
    final next = fn(_preset);
    ref.read(themeProvider.notifier).updatePreset(next);
  }

  @override
  Widget build(BuildContext context) {
    final preset = ref.watch(themeProvider).activePreset;
    final isDefault = preset.id == 'default';
    // Material You drives its palette from the system; colors are locked but
    // fonts and background/element effects stay editable.
    final colorsLocked = preset.isMaterialYou;
    final statusBar = MediaQuery.of(context).padding.top;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final bottomPad = ref.watch(navHeightProvider) + 20;
    // Top bar: back arrow + general/chat tabs + the preview toggle (replaces
    // the full-width header). Under it, on the Chat tab, the dropdown of the
    // chat sections, then the preview when it is open — all pinned, so none
    // of it scrolls away.
    const tabRowHeight = 66.0;
    const pickerRowHeight = 44.0;
    final warningHeight = (isDefault || colorsLocked) ? 62.0 : 0.0;
    final onChat = _activeTab == 1;
    final previewHeight = (screenHeight * 0.38).clamp(220.0, 360.0);
    final pinnedHeight =
        tabRowHeight +
        warningHeight +
        (onChat ? pickerRowHeight : 0) +
        (_previewOpen ? previewHeight + 12 : 0);
    final totalTopPadding = statusBar + pinnedHeight;
    // In a desktop window the back button is the title bar's.
    final inWindow = DetachedShellHost.drawsChrome(context);

    return GlazeScaffold(
      extendBodyBehindHeader: true,
      hideHeader: true,
      onBack: () => Navigator.pop(context),
      body: Stack(
        children: [
          Positioned.fill(
            child: AbsorbPointer(
              absorbing: isDefault,
              child: Opacity(
                opacity: isDefault ? 0.45 : 1.0,
                child: _ColorsLockedScope(
                  locked: colorsLocked,
                  child: SwipeTabSwitcher(
                    index: _activeTab,
                    length: 2,
                    onChanged: (i) => setState(() => _activeTab = i),
                    child: TabSlideSwitcher(
                      index: _activeTab,
                      child: IndexedStack(
                        index: _activeTab,
                        children: [
                          _GeneralTab(
                            preset: preset,
                            onUpdate: _update,
                            topPadding: totalTopPadding,
                            bottomPadding: bottomPad,
                          ),
                          _ChatTab(
                            preset: preset,
                            onUpdate: _update,
                            tabId: _chatTabId,
                            topPadding: totalTopPadding,
                            bottomPadding: bottomPad,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(inWindow ? 16 : 4, 10, 16, 8),
                    child: Row(
                      children: [
                        if (!inWindow) ...[
                          IconButton(
                            icon: const Icon(
                              Icons.arrow_back_ios_new_rounded,
                              size: 20,
                            ),
                            color: context.cs.primary,
                            onPressed: () => Navigator.pop(context),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: GlazeTabBar(
                            tabs: [
                              GlazeTabItem(
                                  label: 'tab_general'.tr(), icon: Icons.tune),
                              GlazeTabItem(
                                  label: 'tab_chat'.tr(),
                                  icon: Icons.chat_bubble_outline),
                            ],
                            activeIndex: _activeTab,
                            onChanged: (i) => setState(() => _activeTab = i),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _PreviewToggle(
                          open: _previewOpen,
                          onTap: () =>
                              setState(() => _previewOpen = !_previewOpen),
                        ),
                      ],
                    ),
                  ),
                  if (isDefault || colorsLocked)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: context.cs.surfaceContainerHighest,
                          borderRadius: context.glazeBorderRadius(12),
                          border: Border.all(color: context.cs.outlineVariant),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.info_outline,
                                size: 16, color: context.cs.onSurfaceVariant),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                isDefault
                                    ? 'theme_default_not_editable'.tr()
                                    : 'theme_material_you_colors_locked'.tr(),
                                style: TextStyle(
                                    fontSize: 12,
                                    color: context.cs.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (onChat)
                    SizedBox(
                      height: pickerRowHeight,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                        child: AbsorbPointer(
                          absorbing: isDefault,
                          child: _ChatSectionPicker(
                            preset: preset,
                            tabId: _chatTabId,
                            onChanged: (id) => setState(() => _chatTabId = id),
                          ),
                        ),
                      ),
                    ),
                  if (_previewOpen)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                      child: ThemePreviewCard(height: previewHeight),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The header button that shows and hides the chat preview.
class _PreviewToggle extends StatelessWidget {
  final bool open;
  final VoidCallback onTap;

  const _PreviewToggle({required this.open, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return Tooltip(
      message: open ? 'theme_preview_hide'.tr() : 'theme_preview_show'.tr(),
      child: SizedBox(
        width: 42,
        height: 42,
        child: GlassSurface(
          borderRadius: BorderRadius.circular(21),
          tint: open ? cs.primary : cs.surface,
          border: Border.all(color: cs.primary.withValues(alpha: 0.18)),
          onTap: onTap,
          child: Center(
            child: Icon(
              open ? Icons.visibility_off_outlined : Icons.visibility_outlined,
              size: 20,
              color: open ? cs.onPrimary : cs.primary,
            ),
          ),
        ),
      ),
    );
  }
}

// ─── General Tab ─────────────────────────────────────────────────────────────

class _GeneralTab extends StatelessWidget {
  final ThemePreset preset;
  final void Function(ThemePreset Function(ThemePreset)) onUpdate;
  final double topPadding;
  final double bottomPadding;

  const _GeneralTab({
    required this.preset,
    required this.onUpdate,
    required this.topPadding,
    required this.bottomPadding,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.fromLTRB(0, topPadding + 8, 0, bottomPadding),
      children: [
        MenuGroup(
          header: 'theme_accent_color'.tr(),
          items: [
            _ColorRow(
              label: 'theme_accent_label'.tr(),
              value: preset.accentColor,
              palette: _presetColors,
              allowNull: false,
              showPreviewOverlay: false,
              onChanged: (v) =>
                  onUpdate((p) => p.copyWith(accentColor: v ?? '#C42A4A')),
            ),
            if (!preset.isBuiltIn)
              _FontModeRow(
                label: 'theme_kind'.tr(),
                mode: preset.themeMode,
                modes: const [kThemeModeDark, kThemeModeLight, kThemeModeSystem],
                modeLabels: [
                  'theme_dark'.tr(),
                  'theme_light'.tr(),
                  'theme_kind_device'.tr(),
                ],
                onChanged: (v) => onUpdate((p) => p.copyWith(themeMode: v)),
              ),
            // The app's own layout around the chat (app_layout.dart). Picking
            // a base drops any single switches the theme file overrode.
            _FontModeRow(
              label: 'theme_app_layout'.tr(),
              mode: preset.appLayoutValue.base,
              modes: [for (final skin in AppSkins.all) skin.id],
              modeLabels: [for (final skin in AppSkins.all) skin.name],
              onChanged: (v) => onUpdate(
                (p) => p.copyWith(
                  appLayout: v == kAppLayoutGlaze
                      ? const <String, dynamic>{}
                      : <String, dynamic>{'base': v},
                ),
              ),
            ),
          ],
        ),
        MenuGroup(
          header: 'theme_app_font'.tr(),
          items: [
            _FontModeRow(
              label: 'tab_font'.tr(),
              mode: preset.uiFontMode,
              modes: const ['glaze', 'geist', 'system', 'custom', 'google'],
              modeLabels: ['theme_font_glaze'.tr(), 'theme_font_geist'.tr(), 'theme_font_system'.tr(), 'theme_font_custom'.tr(), 'theme_font_google'.tr()],
              onChanged: (v) async {
                if (v == 'custom') {
                  await _pickCustomFont(context, onUpdate, isUi: true, preset: preset);
                } else if (v == 'google') {
                  await _pickGoogleFont(context, onUpdate, isUi: true, preset: preset);
                } else {
                  onUpdate((p) => p.copyWith(uiFontMode: v));
                }
              },
            ),
            if (preset.uiFontMode == 'google' && preset.googleFontName != null)
              _GoogleFontDisplayRow(
                fontName: preset.googleFontName!,
                onTap: () => _pickGoogleFont(context, onUpdate, isUi: true, preset: preset),
                onClear: () => onUpdate((p) => p.copyWith(uiFontMode: 'glaze', googleFontName: null)),
              ),
            _ColorRow(
              label: 'theme_ui_text_color'.tr(),
              value: preset.uiTextColor,
              palette: _presetUiColors,
              allowNull: true,
              showPreviewOverlay: false,
              nullLabel: 'theme_auto'.tr(),
              onChanged: (v) => onUpdate((p) => p.copyWith(uiTextColor: v)),
            ),
            _ColorRow(
              label: 'theme_ui_text_gray_color'.tr(),
              value: preset.uiTextGrayColor,
              palette: _presetUiColors,
              allowNull: true,
              showPreviewOverlay: false,
              nullLabel: 'theme_auto'.tr(),
              onChanged: (v) =>
                  onUpdate((p) => p.copyWith(uiTextGrayColor: v)),
            ),
            _FontSizeRow(
              label: 'Font Size',
              value: preset.uiFontSize,
              min: 12,
              max: 20,
              onChanged: (v) => onUpdate((p) => p.copyWith(uiFontSize: v)),
            ),
            _SliderRow(
              label: 'theme_letter_spacing'.tr(),
              value: preset.uiLetterSpacing,
              min: -1,
              max: 3,
              divisions: 8,
              unit: 'px',
              onChanged: (v) =>
                  onUpdate((p) => p.copyWith(uiLetterSpacing: v)),
            ),
            _SliderRow(
              label: 'theme_font_weight'.tr(),
              value: preset.uiFontWeight.toDouble(),
              min: 100,
              max: 900,
              divisions: 8,
              unit: '',
              onChanged: (v) => onUpdate(
                (p) => p.copyWith(uiFontWeight: _weightFromSlider(v)),
              ),
            ),
          ],
        ),
        MenuGroup(
          header: 'theme_ui_effects'.tr(),
          items: [
            MenuSubHeader('theme_background_effects'.tr()),
            _ColorRow(
              label: 'Color',
              value: preset.uiColor,
              palette: _presetUiColors,
              allowNull: true,
              showPreviewOverlay: false,
              nullLabel: 'theme_auto'.tr(),
              onChanged: (v) => onUpdate((p) => p.copyWith(uiColor: v)),
            ),
            _SliderRow(
              label: 'theme_opacity'.tr(),
              value: preset.elementOpacity,
              min: 0.1,
              max: 1.0,
              divisions: 18,
              unit: '%',
              displayMultiplier: 100,
              onChanged: (v) =>
                  onUpdate((p) => p.copyWith(elementOpacity: v)),
            ),
            _SliderRow(
              label: 'theme_blur'.tr(),
              value: preset.elementBlur,
              min: 0,
              max: 40,
              divisions: 40,
              unit: 'px',
              onChanged: (v) => onUpdate((p) => p.copyWith(elementBlur: v)),
            ),
            _SliderRow(
              label: 'theme_noise_opacity'.tr(),
              value: preset.noiseOpacity,
              min: 0,
              max: 0.15,
              divisions: 30,
              unit: '%',
              displayMultiplier: 100,
              onChanged: (v) =>
                  onUpdate((p) => p.copyWith(noiseOpacity: v)),
            ),
            _SliderRow(
              label: 'theme_noise_intensity'.tr(),
              value: preset.noiseIntensity,
              min: 0.1,
              max: 2,
              divisions: 19,
              unit: '',
              onChanged: (v) =>
                  onUpdate((p) => p.copyWith(noiseIntensity: v)),
            ),
            MenuSubHeader('theme_corners'.tr()),
            _SliderRow(
              label: 'theme_corner_scale'.tr(),
              value: preset.cornerScale,
              min: 0,
              max: 2,
              divisions: 20,
              unit: '%',
              displayMultiplier: 100,
              onChanged: (v) => onUpdate((p) => p.copyWith(cornerScale: v)),
            ),
            _SliderRow(
              label: 'theme_avatar_roundness'.tr(),
              value: preset.avatarRoundness,
              min: 0,
              max: 1,
              divisions: 20,
              unit: '%',
              displayMultiplier: 100,
              onChanged: (v) =>
                  onUpdate((p) => p.copyWith(avatarRoundness: v)),
            ),
            MenuSubHeader('theme_border'.tr()),
            _ColorRow(
              label: 'theme_border_color'.tr(),
              value: preset.borderColor,
              palette: _presetUiColors,
              allowNull: true,
              showPreviewOverlay: false,
              nullLabel: 'theme_auto'.tr(),
              onChanged: (v) => onUpdate((p) => p.copyWith(borderColor: v)),
            ),
            _SliderRow(
              label: 'theme_border_width'.tr(),
              value: preset.borderWidth,
              min: 0,
              max: 5,
              divisions: 10,
              unit: 'px',
              onChanged: (v) => onUpdate((p) => p.copyWith(borderWidth: v)),
            ),
            _SliderRow(
              label: 'theme_border_opacity'.tr(),
              value: preset.borderOpacity,
              min: 0,
              max: 1,
              divisions: 20,
              unit: '%',
              displayMultiplier: 100,
              onChanged: (v) =>
                  onUpdate((p) => p.copyWith(borderOpacity: v)),
            ),
          ],
        ),
        MenuGroup(
          header: 'theme_background_effects'.tr(),
          items: [
            if (!preset.hasBgImage)
              _ColorRow(
                label: 'theme_ui_color'.tr(),
                value: preset.bgColor,
                palette: _presetUiColors,
                allowNull: true,
                showPreviewOverlay: false,
                nullLabel: 'theme_auto'.tr(),
                onChanged: (v) => onUpdate((p) => p.copyWith(bgColor: v)),
              ),
            _BgImageRow(
              hasImage: preset.hasBgImage,
              onPicked: (dataUri) =>
                  onUpdate((p) => p.copyWith(bgImage: dataUri)),
              onReset: () => onUpdate((p) => p.copyWith(bgImage: null)),
            ),
            if (preset.hasBgImage) ...[
              _SliderRow(
                label: 'theme_dimming'.tr(),
                // 0 = untouched image, 1 = fully black overlay.
                value: preset.bgDim,
                min: 0,
                max: 1,
                divisions: 20,
                unit: '%',
                displayMultiplier: 100,
                onChanged: (v) => onUpdate((p) => p.copyWith(bgDim: v)),
              ),
              _SliderRow(
                label: 'theme_bg_blur'.tr(),
                value: preset.bgBlur,
                min: 0,
                max: 20,
                divisions: 20,
                unit: 'px',
                onChanged: (v) => onUpdate((p) => p.copyWith(bgBlur: v)),
              ),
            ],
            _SliderRow(
              label: 'theme_bg_noise_opacity'.tr(),
              value: preset.bgNoiseOpacity,
              min: 0,
              max: 0.2,
              divisions: 40,
              unit: '%',
              displayMultiplier: 100,
              onChanged: (v) =>
                  onUpdate((p) => p.copyWith(bgNoiseOpacity: v)),
            ),
            _SliderRow(
              label: 'theme_bg_noise_intensity'.tr(),
              value: preset.bgNoiseIntensity,
              min: 0.1,
              max: 2,
              divisions: 19,
              unit: '',
              onChanged: (v) =>
                  onUpdate((p) => p.copyWith(bgNoiseIntensity: v)),
            ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

// ─── Shared row widgets ───────────────────────────────────────────────────────

// ─── Slider row ───────────────────────────────────────────────────────────────

class _SliderRow extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String unit;
  final double displayMultiplier;
  final ValueChanged<double> onChanged;

  const _SliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.unit,
    required this.onChanged,
    this.displayMultiplier = 1.0,
  });

  @override
  Widget build(BuildContext context) {
    final display = (value * displayMultiplier);
    final displayStr = display == display.roundToDouble()
        ? display.toInt().toString()
        : display.toStringAsFixed(1);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 130,
            child: Text(label, style: TextStyle(fontSize: 15, color: context.cs.onSurfaceVariant, fontWeight: FontWeight.w400)),
          ),
          Expanded(
            child: GlazeSlider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
            ),
          ),
          SizedBox(
            width: 44,
            child: Text(
              unit == '%' ? '$displayStr%' : unit.isEmpty ? displayStr : '$displayStr$unit',
              style: TextStyle(fontSize: 12, color: context.cs.onSurfaceVariant),
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );
  }
}

/// A message-metadata row that can either follow the app setting or override it
/// for this preset.
///
/// The small include switch on the left is the override; the trailing switch is
/// the value, disabled while the row follows the app setting so it reads as
/// inherited rather than editable.
class _MetaOverrideRow extends StatelessWidget {
  final String label;
  final bool overridden;
  final bool shown;
  final ValueChanged<bool> onOverrideChanged;
  final ValueChanged<bool> onChanged;

  const _MetaOverrideRow({
    required this.label,
    required this.overridden,
    required this.shown,
    required this.onOverrideChanged,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return MenuSwitchItem(
      label: label,
      description: overridden
          ? 'theme_override_app_setting'.tr()
          : 'theme_follows_app_setting'.tr(),
      included: overridden,
      onIncludedChanged: onOverrideChanged,
      value: shown,
      onChanged: onChanged,
    );
  }
}

class _SwitchRow extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 15,
                color: context.cs.onSurfaceVariant,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

// ─── Font size row (System / Custom toggle + slider) ─────────────────────────

class _FontSizeRow extends StatelessWidget {
  final String label;
  final dynamic value; // 'system' or num
  final double min;
  final double max;
  final ValueChanged<dynamic> onChanged;

  const _FontSizeRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  bool get _isSystem => value is String;
  double get _numVal => _isSystem ? 14.0 : (value as num).toDouble();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
          child: Row(
            children: [
              SizedBox(
                width: 130,
                child: Text(label, style: TextStyle(fontSize: 15, color: context.cs.onSurfaceVariant, fontWeight: FontWeight.w400)),
              ),
              const Spacer(),
              GlazeActionChip(
                icon: Icons.text_fields_rounded,
                label: _isSystem
                    ? 'theme_system_font_size'.tr()
                    : '${_numVal.toInt()}px',
                tooltip: label,
                onTap: () => onChanged(_isSystem ? 14.0 : 'system'),
              ),
            ],
          ),
        ),
        if (!_isSystem)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const SizedBox(width: 130),
                Expanded(
                  child: GlazeSlider(
                    value: _numVal.clamp(min, max),
                    min: min,
                    max: max,
                    divisions: (max - min).toInt(),
                    onChanged: (v) => onChanged(v),
                  ),
                ),
                SizedBox(
                  width: 44,
                  child: Text(
                    '${_numVal.toInt()}px',
                    style: TextStyle(fontSize: 12, color: context.cs.onSurfaceVariant),
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

int _weightFromSlider(double value) {
  return (((value / 100).round()) * 100).clamp(100, 900);
}

// ─── Font mode row ───────────────────────────────────────────────────────────

class _FontModeRow extends StatelessWidget {
  final String label;
  final String mode;
  final List<String> modes;
  final List<String> modeLabels;
  final ValueChanged<String> onChanged;

  const _FontModeRow({
    required this.label,
    required this.mode,
    required this.modes,
    required this.modeLabels,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 130,
            child: Text(label, style: TextStyle(fontSize: 15, color: context.cs.onSurfaceVariant, fontWeight: FontWeight.w400)),
          ),
          const Spacer(),
          MouseRegion(cursor: SystemMouseCursors.click, child: GestureDetector(
            onTap: () {
              GlazeBottomSheet.show<void>(
                context,
                title: label,
                items: List.generate(
                  modes.length,
                  (i) => BottomSheetItem(
                    label: modeLabels[i],
                    icon: modes[i] == mode ? Icons.check : null,
                    onTap: () {
                      Navigator.pop(context);
                      if (modes[i] != mode) onChanged(modes[i]);
                    },
                  ),
                ),
              );
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  modeLabels[modes.indexOf(mode).clamp(0, modeLabels.length - 1)],
                  style: TextStyle(color: context.cs.primary, fontSize: 14),
                ),
                Icon(Icons.arrow_drop_down, color: context.cs.primary),
              ],
            ),
          )),
        ],
      ),
    );
  }
}

// ─── Color row ───────────────────────────────────────────────────────────────

/// Propagates a "colors are locked" flag (built-in Material You theme) down to
/// every [_ColorRow] without threading a parameter through each call site.
class _ColorsLockedScope extends InheritedWidget {
  final bool locked;

  const _ColorsLockedScope({required this.locked, required super.child});

  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_ColorsLockedScope>()
          ?.locked ??
      false;

  @override
  bool updateShouldNotify(_ColorsLockedScope oldWidget) =>
      oldWidget.locked != locked;
}

class _ColorRow extends ConsumerWidget {
  final String label;
  final String? value; // null = auto
  final List<String> palette;
  final bool allowNull;
  final String nullLabel;
  final bool showPreviewOverlay;
  final ValueChanged<String?> onChanged;
  // Gradient support (bubble rows). When [allowGradient] is true the picker
  // exposes a Solid/Gradient mode toggle. [gradient] is the encoded
  // "angle|#hex1|#hex2" string (null = solid mode).
  final bool allowGradient;
  final String? gradient;
  final ValueChanged<String?>? onGradientChanged;

  const _ColorRow({
    required this.label,
    required this.value,
    required this.palette,
    required this.allowNull,
    required this.onChanged,
    this.nullLabel = 'Auto',
    this.showPreviewOverlay = true,
    this.allowGradient = false,
    this.gradient,
    this.onGradientChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locked = _ColorsLockedScope.of(context);
    final gradientValue =
        allowGradient ? _decodeGradient(gradient) : null;
    final current = value != null && value!.isNotEmpty ? _hex(value!) : null;
    final textOnCurrent = current != null
        ? (current.computeLuminance() > 0.5 ? Colors.black : Colors.white)
        : context.cs.onSurfaceVariant;
    return Opacity(
      opacity: locked ? 0.4 : 1.0,
      child: InkWell(
        mouseCursor: SystemMouseCursors.click,
        onTap: locked
            ? null
            : () => _openPicker(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: context.cs.onSurfaceVariant,
                    fontSize: 15,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
              if (locked)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Icon(Icons.lock_outline,
                      size: 16, color: context.cs.onSurfaceVariant),
                ),
              Container(
                constraints: const BoxConstraints(minWidth: 48),
                height: 24,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: gradientValue == null
                      ? (current ?? Colors.transparent)
                      : null,
                  gradient: gradientValue,
                  borderRadius: context.glazeBorderRadius(12),
                  border: Border.all(
                    color: context.cs.outlineVariant.withValues(
                        alpha: (current == null && gradientValue == null)
                            ? 0.6
                            : 0.3),
                    width: 1,
                  ),
                ),
                child: (current == null && gradientValue == null)
                    ? Text(
                        nullLabel,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: textOnCurrent,
                        ),
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Decode the stored "angle|#hex1|#hex2" string into a [LinearGradient]
  /// for the row swatch. Returns null when absent/invalid.
  static LinearGradient? _decodeGradient(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final parts = raw.split('|');
    if (parts.length != 3) return null;
    final angle = double.tryParse(parts[0]);
    if (angle == null) return null;
    final rad = angle * 3.141592653589793 / 180.0;
    final dx = math.sin(rad);
    final dy = -math.cos(rad);
    return LinearGradient(
      begin: Alignment(-dx, -dy),
      end: Alignment(dx, dy),
      colors: [_hex(parts[1]), _hex(parts[2])],
    );
  }

  Future<void> _openPicker(BuildContext context) {
    return showThemeColorPicker(
      context,
      label: label,
      showPreviewOverlay: showPreviewOverlay,
      current: value,
      palette: palette,
      allowNull: allowNull,
      nullLabel: nullLabel,
      onChanged: onChanged,
      allowGradient: allowGradient,
      gradient: gradient,
      onGradientChanged: onGradientChanged,
    );
  }
}

// ─── Background image row ─────────────────────────────────────────────────────

class _BgImageRow extends StatelessWidget {
  final bool hasImage;
  final ValueChanged<String> onPicked;
  final VoidCallback onReset;

  const _BgImageRow({
    required this.hasImage,
    required this.onPicked,
    required this.onReset,
  });

  Future<void> _pick(BuildContext context) async {
    try {
      // Picker is left unrestricted (FileType.any) so AVIF/WebP stay selectable
      // on every platform; the accepted formats are enforced below instead.
      final result = await FilePicker.pickFiles(
        type: FileType.any,
      dialogTitle: 'theme_select_image'.tr(),
      withData: true,
    );
      if (result == null || result.files.isEmpty) return;
      final picked = result.files.first;
      final path = picked.path;
      if (path == null) return;
      // Accept only formats that render reliably as a background. Anything else
      // (gif animations aside — those are fine — but mp4/webm/etc.) is rejected
      // here rather than silently saved with a wrong mime, which corrupts the
      // preset and makes the previous background reappear on the next change.
      const mimeByExt = <String, String>{
        'gif': 'image/gif',
        'jpg': 'image/jpeg',
        'jpeg': 'image/jpeg',
        'png': 'image/png',
        'avif': 'image/avif',
        'webp': 'image/webp',
      };
      final ext = picked.extension?.toLowerCase() ??
          path.split('.').last.toLowerCase();
      final mime = mimeByExt[ext];
      if (mime == null) {
        if (context.mounted) {
          GlazeErrorDialog.show(
            context,
            'theme_unsupported_image_format'.tr(),
          );
        }
        return;
      }
      final bytes = await File(path).readAsBytes();
      final dataUri = 'data:$mime;base64,${base64Encode(bytes)}';
      onPicked(dataUri);
    } catch (e) {
      if (context.mounted) {
        GlazeErrorDialog.show(context, e, prefix: 'theme_failed_load_image'.tr());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          mouseCursor: SystemMouseCursors.click,
          onTap: () => _pick(context),
          child: Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(Icons.image_outlined,
                    size: 22, color: const Color(0xFF99A2AD)),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    hasImage
                    ? 'theme_replace_background_image'.tr()
                    : 'theme_select_image'.tr(),
                    style: TextStyle(
                      color: context.cs.onSurfaceVariant,
                      fontSize: 15,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (hasImage)
          InkWell(
            mouseCursor: SystemMouseCursors.click,
            onTap: onReset,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.delete_outline,
                      size: 22, color: Color(0xFFFF4444)),
                  SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      'theme_reset_background'.tr(),
                      style: TextStyle(
                        color: Color(0xFFFF4444),
                        fontSize: 15,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ─── Google Fonts ─────────────────────────────────────────────────────────────

const _kPopularGoogleFonts = [
  'Roboto', 'Open Sans', 'Lato', 'Montserrat', 'Oswald',
  'Raleway', 'Poppins', 'Nunito', 'Ubuntu', 'Playfair Display',
  'Merriweather', 'PT Sans', 'Source Sans 3', 'Rubik', 'Work Sans',
  'Fira Sans', 'Quicksand', 'Barlow', 'Mulish', 'Karla',
  'Inconsolata', 'Bitter', 'Cabin', 'Lora', 'Josefin Sans',
  'Arimo', 'Dosis', 'Libre Baskerville', 'Oxygen', 'Crimson Text',
  'Exo 2', 'Abel', 'Comfortaa', 'Varela Round', 'Pacifico',
  'Lobster', 'Dancing Script', 'Satisfy', 'Caveat', 'Shadows Into Light',
  'Courier Prime', 'Space Mono', 'IBM Plex Mono', 'JetBrains Mono',
  'Anonymous Pro', 'Roboto Mono', 'Source Code Pro', 'Fira Code',
];

Future<void> _pickGoogleFont(
  BuildContext context,
  void Function(ThemePreset Function(ThemePreset)) onUpdate, {
  required bool isUi,
  required ThemePreset preset,
}) async {
  final selected = await showGlazeSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _GoogleFontPickerSheet(),
  );
  if (selected != null && selected.isNotEmpty) {
    if (isUi) {
      onUpdate((p) => p.copyWith(uiFontMode: 'google', googleFontName: selected));
    } else {
      onUpdate((p) => p.copyWith(chatFontMode: 'google', chatGoogleFontName: selected));
    }
  }
}

class _GoogleFontPickerSheet extends StatefulWidget {
  @override
  State<_GoogleFontPickerSheet> createState() => _GoogleFontPickerSheetState();
}

class _GoogleFontPickerSheetState extends State<_GoogleFontPickerSheet> {
  final _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final filtered = _kPopularGoogleFonts
        .where((f) => f.toLowerCase().contains(_query.toLowerCase()))
        .toList();
    return ClipRRect(
      borderRadius: BorderRadius.vertical(top: Radius.circular(context.glazeRadius(24))),
      child: Container(
        color: cs.surface.withValues(alpha: 0.95),
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(
                    color: cs.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(
                    'theme_font_google'.tr(),
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: cs.onSurface),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: GlazeTextField(
                    controller: _controller,
                    hint: 'theme_search_fonts'.tr(),
                    isDense: true,
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    child: MenuGroup(
                      items: [
                        for (final font in filtered)
                          MenuItem(
                            label: font,
                            onTap: () => Navigator.pop(context, font),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GoogleFontDisplayRow extends StatelessWidget {
  final String fontName;
  final VoidCallback onTap;
  final VoidCallback onClear;

  const _GoogleFontDisplayRow({
    required this.fontName,
    required this.onTap,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Row(
        children: [
          const SizedBox(width: 130),
          Expanded(
            child: MouseRegion(cursor: SystemMouseCursors.click, child: GestureDetector(
              onTap: onTap,
              child: Text(
                fontName,
                style: TextStyle(color: context.cs.primary, fontSize: 14),
              ),
            )),
          ),
          MouseRegion(cursor: SystemMouseCursors.click, child: GestureDetector(
            onTap: onClear,
            child: Icon(Icons.close, size: 18, color: context.cs.onSurfaceVariant),
          )),
        ],
      ),
    );
  }
}
