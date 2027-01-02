import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/state/shared_prefs_provider.dart';
import '../../../shared/theme/theme_preset.dart';
import '../../../shared/theme/ui_scale.dart';
import '../../../shared/widgets/glass_surface.dart';
import '../../../shared/widgets/glaze_bottom_sheet.dart';
import '../../../shared/widgets/menu_group.dart';
import '../theme_preview.dart';

const _customColorHistoryKey = 'themeEditorCustomColorHistory';
const _customColorHistoryLimit = 8;
const double _kPickerMaxWidth = 520.0;
const double _kWideBreakpoint = 560.0;

Color parseHexColor(String hex, {Color fallback = const Color(0xFFC42A4A)}) {
  return tryParseHexColor(hex) ?? fallback;
}

Color? tryParseHexColor(String hex) {
  try {
    final clean = hex.trim().replaceFirst('#', '');
    if (clean.length == 6) return Color(int.parse('FF$clean', radix: 16));
    if (clean.length == 8) return Color(int.parse(clean, radix: 16));
    return null;
  } catch (_) {
    return null;
  }
}

String colorToHex(Color c) {
  final r = (c.r * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  final g = (c.g * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  final b = (c.b * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  return '#$r$g$b'.toUpperCase();
}

/// Opens the theme color picker overlay with an optional live chat preview
/// stacked above it. Constrained to [_kPickerMaxWidth] on wide/desktop screens.
Future<void> showThemeColorPicker(
  BuildContext context, {
  required String label,
  required bool showPreviewOverlay,
  required String? current,
  required List<String> palette,
  required bool allowNull,
  required String nullLabel,
  required ValueChanged<String?> onChanged,
  bool allowGradient = false,
  String? gradient,
  ValueChanged<String?>? onGradientChanged,
}) {
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 200),
      pageBuilder: (context, animation, secondaryAnimation) {
        return ThemeColorPickerOverlay(
          label: label,
          showPreviewOverlay: showPreviewOverlay,
          current: current,
          palette: palette,
          allowNull: allowNull,
          nullLabel: nullLabel,
          onChanged: onChanged,
          allowGradient: allowGradient,
          gradient: gradient,
          onGradientChanged: onGradientChanged,
        );
      },
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        return FadeTransition(opacity: animation, child: child);
      },
    ),
  );
}

class ThemeColorPickerOverlay extends StatefulWidget {
  final String label;
  final bool showPreviewOverlay;
  final String? current;
  final List<String> palette;
  final bool allowNull;
  final String nullLabel;
  final ValueChanged<String?> onChanged;
  final bool allowGradient;
  final String? gradient;
  final ValueChanged<String?>? onGradientChanged;

  const ThemeColorPickerOverlay({
    super.key,
    required this.label,
    required this.showPreviewOverlay,
    required this.current,
    required this.palette,
    required this.allowNull,
    required this.nullLabel,
    required this.onChanged,
    this.allowGradient = false,
    this.gradient,
    this.onGradientChanged,
  });

  @override
  State<ThemeColorPickerOverlay> createState() =>
      _ThemeColorPickerOverlayState();
}

class _ThemeColorPickerOverlayState extends State<ThemeColorPickerOverlay> {
  static const double _dismissThreshold = 80;
  static const double _previewTop = 12.0;
  static const double _previewGap = 10.0;
  static const double _minSheetHeight = 260.0;

  final GlobalKey<ThemeColorPickerSheetState> _sheetKey = GlobalKey();
  double _dragOffset = 0;
  bool _closing = false;

  Future<void> _close() async {
    if (_closing) return;
    setState(() {
      _closing = true;
      _dragOffset = 0;
    });
    await _sheetKey.currentState?.persistCustomHistoryIfEdited();
    await Future<void>.delayed(const Duration(milliseconds: 180));
    if (!mounted) return;
    final nav = Navigator.of(context);
    if (nav.canPop()) nav.pop();
  }

  void _onHandleDragUpdate(DragUpdateDetails details) {
    if (details.primaryDelta == null) return;
    final next = (_dragOffset + details.primaryDelta!).clamp(0.0, 400.0);
    setState(() => _dragOffset = next);
  }

  void _onHandleDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (_dragOffset > _dismissThreshold || velocity > 700) {
      _close();
      return;
    }
    setState(() => _dragOffset = 0);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _sheetKey.currentState?.persistCustomHistoryIfEdited();
        }
      },
      child: SafeArea(
      bottom: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availH = constraints.maxHeight;
          final isWide = constraints.maxWidth > _kWideBreakpoint;
          final maxW = isWide ? _kPickerMaxWidth : constraints.maxWidth;
          final horizontalPad = isWide ? 16.0 : 10.0;
          final previewHeight = (availH * 0.34).clamp(180.0, 300.0);
          double? sheetMax;
          if (widget.showPreviewOverlay) {
            final reserved = _previewTop + previewHeight + _previewGap + 8;
            sheetMax = (availH - reserved).clamp(_minSheetHeight, availH);
          }

          return Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _close,
                ),
              ),
              if (widget.showPreviewOverlay)
                Positioned(
                  top: _previewTop,
                  left: horizontalPad,
                  right: horizontalPad,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxW),
                      child: ThemePreviewCard(
                        height: previewHeight,
                        showChrome: false,
                      ),
                    ),
                  ),
                ),
              Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    horizontalPad,
                    8,
                    horizontalPad,
                    isWide ? 12 : 0,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxW),
                    child: AnimatedSlide(
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOutCubic,
                      offset: _closing
                          ? const Offset(0, 1.05)
                          : Offset(0, _dragOffset / 400),
                      child: Transform.translate(
                        offset: Offset(0, _dragOffset),
                        child: ThemeColorPickerSheet(
                          key: _sheetKey,
                          label: widget.label,
                          current: widget.current,
                          palette: widget.palette,
                          allowNull: widget.allowNull,
                          nullLabel: widget.nullLabel,
                          onChanged: widget.onChanged,
                          onClose: _close,
                          allowGradient: widget.allowGradient,
                          gradient: widget.gradient,
                          onGradientChanged: widget.onGradientChanged,
                          maxHeight: sheetMax,
                          roundedAllCorners: isWide,
                          onHeaderDragUpdate: _onHandleDragUpdate,
                          onHeaderDragEnd: _onHandleDragEnd,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
    );
  }
}

class ThemeColorPickerSheet extends ConsumerStatefulWidget {
  final String label;
  final String? current;
  final List<String> palette;
  final bool allowNull;
  final String nullLabel;
  final ValueChanged<String?> onChanged;
  final Future<void> Function() onClose;
  final bool allowGradient;
  final String? gradient;
  final ValueChanged<String?>? onGradientChanged;
  final double? maxHeight;
  final bool roundedAllCorners;
  final GestureDragUpdateCallback? onHeaderDragUpdate;
  final GestureDragEndCallback? onHeaderDragEnd;

  const ThemeColorPickerSheet({
    super.key,
    required this.label,
    required this.current,
    required this.palette,
    required this.allowNull,
    required this.nullLabel,
    required this.onChanged,
    required this.onClose,
    this.allowGradient = false,
    this.gradient,
    this.onGradientChanged,
    this.maxHeight,
    this.roundedAllCorners = false,
    this.onHeaderDragUpdate,
    this.onHeaderDragEnd,
  });

  @override
  ConsumerState<ThemeColorPickerSheet> createState() =>
      ThemeColorPickerSheetState();
}

class ThemeColorPickerSheetState extends ConsumerState<ThemeColorPickerSheet> {
  late TextEditingController _hexCtrl;
  late String _committedHex;
  bool _isAuto = false;
  bool _hasEditedCustom = false;
  List<String> _recentCustomHexes = const [];
  String? _error;
  bool _isHslMode = true;
  bool _showAdvancedEditor = false;

  // Canonical HSV for the 2D spectrum + rainbow hue bar (preserves hue even at
  // S=0 or V=0 so dragging to black/white never snaps hue back to red).
  late double _hsvH, _hsvS, _hsvV;
  // Synced HSL & RGB channel values.
  late double _h, _s, _l;
  late int _r, _g, _b;

  // ── Gradient mode state ──
  bool _gradientMode = false;
  int _activeStop = 0;
  late Color _gColor1;
  late Color _gColor2;
  double _gAngle = 135;

  @override
  void initState() {
    super.initState();
    final initialRaw = widget.current?.trim();
    final parsedInitial =
        initialRaw != null && initialRaw.isNotEmpty
            ? tryParseHexColor(initialRaw)
            : null;
    final seedColor =
        parsedInitial ??
        (widget.palette.isNotEmpty
            ? parseHexColor(widget.palette.first)
            : const Color(0xFFC42A4A));

    _isAuto = widget.allowNull && parsedInitial == null;
    _committedHex = _isAuto ? '' : colorToHex(seedColor);
    _hexCtrl = TextEditingController(text: _committedHex);
    _loadChannelsFromColor(seedColor);
    _initGradientState(seedColor);
    _loadCustomColorHistory();
  }

  void _initGradientState(Color fallback) {
    _gColor1 = fallback;
    _gColor2 = _defaultSecondStop(fallback);
    final raw = widget.gradient;
    if (widget.allowGradient && raw != null && raw.isNotEmpty) {
      final parts = raw.split('|');
      if (parts.length == 3) {
        _gAngle = double.tryParse(parts[0]) ?? 135;
        _gColor1 = tryParseHexColor(parts[1]) ?? fallback;
        _gColor2 = tryParseHexColor(parts[2]) ?? _defaultSecondStop(fallback);
        _gradientMode = true;
        _isAuto = false;
        _showAdvancedEditor = true;
        _loadEditorFromColor(_gColor1);
      }
    }
  }

  static Color _defaultSecondStop(Color base) {
    final hsl = HSLColor.fromColor(base);
    final shift = hsl.lightness > 0.5 ? -0.22 : 0.22;
    return hsl
        .withLightness((hsl.lightness + shift).clamp(0.0, 1.0))
        .toColor();
  }

  void _loadChannelsFromColor(Color c) {
    final hsv = HSVColor.fromColor(c);
    final hsl = HSLColor.fromColor(c);
    _hsvH = hsv.hue;
    _hsvS = hsv.saturation;
    _hsvV = hsv.value;
    _h = hsl.hue;
    _s = hsl.saturation;
    _l = hsl.lightness;
    _r = (c.r * 255).round();
    _g = (c.g * 255).round();
    _b = (c.b * 255).round();
  }

  void _loadEditorFromColor(Color c) {
    _loadChannelsFromColor(c);
    _isAuto = false;
    _committedHex = colorToHex(c);
    _setHexText(_committedHex);
    _error = null;
  }

  @override
  void dispose() {
    _hexCtrl.dispose();
    super.dispose();
  }

  void _setHexText(String hex) {
    if (_hexCtrl.text == hex) return;
    _hexCtrl.value = TextEditingValue(
      text: hex,
      selection: TextSelection.collapsed(offset: hex.length),
    );
  }

  Color get _activeColor =>
      tryParseHexColor(_committedHex) ??
      HSVColor.fromAHSV(1.0, _hsvH, _hsvS, _hsvV).toColor();

  void _commitColor(
    Color color, {
    required bool fromCustomControl,
    bool updateHsv = true,
    bool updateHsl = true,
    bool preserveHue = false,
  }) {
    final hex = colorToHex(color);
    final prevHue = preserveHue ? _hsvH : null;
    if (updateHsv) {
      final hsv = HSVColor.fromColor(color);
      final keepHue =
          prevHue != null && (hsv.saturation < 0.001 || hsv.value < 0.001);
      _hsvH = keepHue ? prevHue : hsv.hue;
      _hsvS = hsv.saturation;
      _hsvV = hsv.value;
    }
    if (updateHsl) {
      final hsl = HSLColor.fromColor(color);
      final keepHue =
          prevHue != null &&
          (hsl.saturation < 0.001 ||
              hsl.lightness < 0.001 ||
              hsl.lightness > 0.999);
      _h = keepHue ? prevHue : hsl.hue;
      _s = hsl.saturation;
      _l = hsl.lightness;
    }
    _r = (color.r * 255).round();
    _g = (color.g * 255).round();
    _b = (color.b * 255).round();
    _isAuto = false;
    _committedHex = hex;
    if (fromCustomControl) {
      _hasEditedCustom = true;
    }
    _setHexText(hex);
    setState(() => _error = null);
    _sink(hex);
  }

  void _sink(String hex) {
    if (_gradientMode) {
      final c = parseHexColor(hex);
      if (_activeStop == 0) {
        _gColor1 = c;
      } else {
        _gColor2 = c;
      }
      _emitGradient();
    } else {
      widget.onChanged(hex);
    }
  }

  void _emitGradient() {
    final g = BubbleGradient(_gAngle, _gColor1, _gColor2);
    widget.onGradientChanged?.call(g.encode());
  }

  void _setGradientMode(bool on) {
    if (on == _gradientMode) return;
    setState(() {
      _gradientMode = on;
      if (on) {
        _activeStop = 0;
        _isAuto = false;
        _showAdvancedEditor = true;
        _loadEditorFromColor(_gColor1);
      }
    });
    if (on) {
      _emitGradient();
    } else {
      widget.onGradientChanged?.call(null);
      widget.onChanged(_isAuto || _committedHex.isEmpty ? null : _committedHex);
    }
  }

  void _selectStop(int i) {
    if (i == _activeStop) return;
    setState(() {
      _activeStop = i;
      _showAdvancedEditor = true;
      _loadEditorFromColor(i == 0 ? _gColor1 : _gColor2);
    });
  }

  void _onSpectrumChanged(double sat, double val) {
    _hsvS = sat.clamp(0.0, 1.0);
    _hsvV = val.clamp(0.0, 1.0);
    final color = HSVColor.fromAHSV(1.0, _hsvH, _hsvS, _hsvV).toColor();
    _commitColor(
      color,
      fromCustomControl: true,
      updateHsv: false,
      updateHsl: true,
      preserveHue: true,
    );
  }

  void _onHueBarChanged(double hue) {
    _hsvH = hue.clamp(0.0, 360.0);
    _h = _hsvH;
    final color = HSVColor.fromAHSV(1.0, _hsvH, _hsvS, _hsvV).toColor();
    _commitColor(
      color,
      fromCustomControl: true,
      updateHsv: false,
      updateHsl: true,
      preserveHue: true,
    );
  }

  void _onHslSliderChanged({double? h, double? s, double? l}) {
    if (h != null) {
      _h = h.clamp(0.0, 360.0);
      _hsvH = _h;
    }
    if (s != null) _s = s.clamp(0.0, 1.0);
    if (l != null) _l = l.clamp(0.0, 1.0);
    final color = HSLColor.fromAHSL(1.0, _h, _s, _l).toColor();
    _commitColor(
      color,
      fromCustomControl: true,
      updateHsv: true,
      updateHsl: false,
      preserveHue: true,
    );
  }

  void _onRgbSliderChanged({int? r, int? g, int? b}) {
    if (r != null) _r = r.clamp(0, 255);
    if (g != null) _g = g.clamp(0, 255);
    if (b != null) _b = b.clamp(0, 255);
    final color = Color.fromARGB(255, _r, _g, _b);
    _commitColor(color, fromCustomControl: true);
  }

  void _onHexChanged(String hex) {
    final clean = hex.trim();
    if (clean.isEmpty) {
      setState(() {
        _error = null;
        if (widget.allowNull && !_gradientMode) {
          _isAuto = true;
          _committedHex = '';
        }
      });
      if (widget.allowNull && !_gradientMode) widget.onChanged(null);
      return;
    }
    final h = clean.startsWith('#') ? clean : '#$clean';
    final parsed = tryParseHexColor(h);
    if (parsed == null) {
      setState(
        () => _error = clean.length >= 6 ? 'theme_invalid_hex_label'.tr() : null,
      );
      return;
    }
    _commitColor(parsed, fromCustomControl: true);
  }

  void _selectAuto() {
    setState(() {
      _isAuto = true;
      _committedHex = '';
      _error = null;
      _hexCtrl.clear();
    });
    widget.onChanged(null);
  }

  Future<void> _loadCustomColorHistory() async {
    final prefs = await ref.read(sharedPreferencesProvider.future);
    final stored = prefs.getStringList(_customColorHistoryKey) ?? const [];
    final cleaned = stored
        .map((e) => e.trim().toUpperCase())
        .where((e) => RegExp(r'^#[0-9A-F]{6}$').hasMatch(e))
        .take(_customColorHistoryLimit)
        .toList();
    if (!mounted) return;
    setState(() {
      _recentCustomHexes = cleaned;
    });
  }

  Future<void> persistCustomHistoryIfEdited() async {
    if (!_hasEditedCustom || _isAuto || _committedHex.trim().isEmpty) return;
    _hasEditedCustom = false;
    final normalized = _committedHex.trim().toUpperCase();
    if (!RegExp(r'^#[0-9A-F]{6}$').hasMatch(normalized)) return;
    final next = [
      normalized,
      ..._recentCustomHexes.where((item) => item.toUpperCase() != normalized),
    ].take(_customColorHistoryLimit).toList();
    final prefs = await ref.read(sharedPreferencesProvider.future);
    await prefs.setStringList(_customColorHistoryKey, next);
    if (!mounted) return;
    setState(() {
      _recentCustomHexes = next;
    });
  }

  bool _isPaletteSelected(String hex) {
    if (_isAuto) return false;
    return colorToHex(parseHexColor(hex)).toUpperCase() ==
        _committedHex.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final currentColor = _activeColor;
    final paletteSwatches = widget.palette.take(8).toList();
    final onPreview =
        currentColor.computeLuminance() > 0.5 ? Colors.black87 : Colors.white;

    final body = Padding(
      padding: EdgeInsets.only(
        left: 16,
        top: 2,
        right: 16,
        bottom:
            MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).padding.bottom +
            14,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header row (draggable to dismiss)
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onVerticalDragUpdate: widget.onHeaderDragUpdate,
              onVerticalDragEnd: widget.onHeaderDragEnd,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    _PickerIconButton(
                      icon: Icons.arrow_back_rounded,
                      onTap: widget.onClose,
                      iconColor: cs.primary,
                      borderColor: cs.outlineVariant,
                      tintColor: cs.surface,
                      size: 42,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Container(
                        height: 42,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: _gradientMode || _isAuto
                              ? cs.surfaceContainerHighest.withValues(alpha: 0.45)
                              : currentColor,
                          gradient: _gradientMode
                              ? _linearGradientFor(_gAngle, _gColor1, _gColor2)
                              : null,
                          borderRadius: context.glazeBorderRadius(21),
                          border: Border.all(
                            color: _isAuto
                                ? cs.outlineVariant
                                : cs.onSurfaceVariant.withValues(alpha: 0.3),
                            width: 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                widget.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: _isAuto
                                      ? cs.onSurface
                                      : (_gradientMode ? Colors.white : onPreview),
                                  shadows: _gradientMode
                                      ? const [
                                          Shadow(
                                            color: Colors.black54,
                                            blurRadius: 4,
                                          ),
                                        ]
                                      : null,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _gradientMode
                                  ? '${_gAngle.round()}°'
                                  : (_isAuto ? widget.nullLabel : _committedHex),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [FontFeature.tabularFigures()],
                                color: _isAuto
                                    ? cs.onSurfaceVariant
                                    : (_gradientMode
                                        ? Colors.white
                                        : onPreview.withValues(alpha: 0.85)),
                                shadows: _gradientMode
                                    ? const [
                                        Shadow(
                                          color: Colors.black54,
                                          blurRadius: 4,
                                        ),
                                      ]
                                    : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            if (widget.allowGradient) ...[
              _ModeToggle(
                isGradient: _gradientMode,
                onSolid: () => _setGradientMode(false),
                onGradient: () => _setGradientMode(true),
              ),
              const SizedBox(height: 12),
            ],
            if (_gradientMode) ...[
              _AngleDialRow(
                angle: _gAngle,
                onChanged: (v) {
                  _gAngle = v;
                  _emitGradient();
                  setState(() {});
                },
              ),
              const SizedBox(height: 10),
              _GradientStopToggle(
                activeStop: _activeStop,
                color1: _gColor1,
                color2: _gColor2,
                onSelect: _selectStop,
              ),
              const SizedBox(height: 12),
            ],

            // Quick swatches + Auto + Custom toggle
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (widget.allowNull && !_gradientMode)
                  _AutoSwatchButton(
                    selected: _isAuto,
                    tooltip: widget.nullLabel,
                    onTap: _selectAuto,
                  ),
                for (final hex in paletteSwatches)
                  _ColorSwatchCircle(
                    color: parseHexColor(hex),
                    selected: _isPaletteSelected(hex),
                    size: 36,
                    onTap: () => _commitColor(
                      parseHexColor(hex),
                      fromCustomControl: false,
                    ),
                  ),
                _CustomEditToggleButton(
                  open: _showAdvancedEditor,
                  activeColor: _isAuto ? null : currentColor,
                  onTap: () {
                    setState(() {
                      _showAdvancedEditor = !_showAdvancedEditor;
                    });
                  },
                ),
              ],
            ),

            if (_recentCustomHexes.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final hex in _recentCustomHexes)
                    _ColorSwatchCircle(
                      color: parseHexColor(hex),
                      selected: !_isAuto &&
                          _committedHex.toUpperCase() == hex.toUpperCase(),
                      size: 30,
                      onTap: () => _commitColor(
                        parseHexColor(hex),
                        fromCustomControl: false,
                      ),
                    ),
                ],
              ),
            ],

            // Expandable 2D spectrum + rainbow hue + HSL/RGB + hex input
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: _showAdvancedEditor
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 14),
                        _ColorSpectrumBox(
                          hue: _hsvH,
                          saturation: _hsvS,
                          value: _hsvV,
                          onChanged: _onSpectrumChanged,
                        ),
                        const SizedBox(height: 12),
                        _GradientTrackSlider(
                          label: 'Hue',
                          valueText: '${_hsvH.round()}°',
                          value: _hsvH,
                          min: 0,
                          max: 360,
                          thumbColor: HSVColor.fromAHSV(1, _hsvH, 1, 1).toColor(),
                          gradient: const LinearGradient(
                            colors: [
                              Color(0xFFFF0000),
                              Color(0xFFFFFF00),
                              Color(0xFF00FF00),
                              Color(0xFF00FFFF),
                              Color(0xFF0000FF),
                              Color(0xFFFF00FF),
                              Color(0xFFFF0000),
                            ],
                          ),
                          onChanged: _onHueBarChanged,
                        ),
                        const SizedBox(height: 12),
                        _ChannelModeToggle(
                          isHsl: _isHslMode,
                          onChanged: (hsl) => setState(() => _isHslMode = hsl),
                        ),
                        const SizedBox(height: 10),
                        if (_isHslMode) ...[
                          _GradientTrackSlider(
                            label: 'Saturation',
                            valueText: '${(_s * 100).round()}%',
                            value: _s * 100,
                            min: 0,
                            max: 100,
                            thumbColor: currentColor,
                            gradient: LinearGradient(
                              colors: [
                                HSLColor.fromAHSL(1, _h, 0, _l).toColor(),
                                HSLColor.fromAHSL(1, _h, 1, _l).toColor(),
                              ],
                            ),
                            onChanged: (v) => _onHslSliderChanged(s: v / 100),
                          ),
                          const SizedBox(height: 8),
                          _GradientTrackSlider(
                            label: 'Lightness',
                            valueText: '${(_l * 100).round()}%',
                            value: _l * 100,
                            min: 0,
                            max: 100,
                            thumbColor: currentColor,
                            gradient: LinearGradient(
                              colors: [
                                Colors.black,
                                HSLColor.fromAHSL(1, _h, _s, 0.5).toColor(),
                                Colors.white,
                              ],
                            ),
                            onChanged: (v) => _onHslSliderChanged(l: v / 100),
                          ),
                        ] else ...[
                          _GradientTrackSlider(
                            label: 'Red',
                            valueText: '$_r',
                            value: _r.toDouble(),
                            min: 0,
                            max: 255,
                            thumbColor: currentColor,
                            gradient: LinearGradient(
                              colors: [
                                Color.fromARGB(255, 0, _g, _b),
                                Color.fromARGB(255, 255, _g, _b),
                              ],
                            ),
                            onChanged: (v) => _onRgbSliderChanged(r: v.round()),
                          ),
                          const SizedBox(height: 8),
                          _GradientTrackSlider(
                            label: 'Green',
                            valueText: '$_g',
                            value: _g.toDouble(),
                            min: 0,
                            max: 255,
                            thumbColor: currentColor,
                            gradient: LinearGradient(
                              colors: [
                                Color.fromARGB(255, _r, 0, _b),
                                Color.fromARGB(255, _r, 255, _b),
                              ],
                            ),
                            onChanged: (v) => _onRgbSliderChanged(g: v.round()),
                          ),
                          const SizedBox(height: 8),
                          _GradientTrackSlider(
                            label: 'Blue',
                            valueText: '$_b',
                            value: _b.toDouble(),
                            min: 0,
                            max: 255,
                            thumbColor: currentColor,
                            gradient: LinearGradient(
                              colors: [
                                Color.fromARGB(255, _r, _g, 0),
                                Color.fromARGB(255, _r, _g, 255),
                              ],
                            ),
                            onChanged: (v) => _onRgbSliderChanged(b: v.round()),
                          ),
                        ],
                        const SizedBox(height: 12),
                        MenuFieldItem(
                          label: 'theme_hex_color'.tr(),
                          controller: _hexCtrl,
                          expandable: false,
                          placeholder: '#C42A4A',
                          helper: _error,
                          helperIsError: true,
                          onChanged: _onHexChanged,
                        ),
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );

    if (widget.roundedAllCorners) {
      return ClipRRect(
        borderRadius: context.glazeBorderRadius(22),
        child: GlazeBottomSheetFrame(
          maxHeightFactor: 0.85,
          maxHeight: widget.maxHeight,
          showHandle: false,
          child: Padding(padding: const EdgeInsets.only(top: 10), child: body),
        ),
      );
    }

    return GlazeBottomSheetFrame(
      maxHeightFactor: 0.85,
      maxHeight: widget.maxHeight,
      child: body,
    );
  }

  static LinearGradient _linearGradientFor(double angle, Color c1, Color c2) {
    final rad = angle * math.pi / 180.0;
    final dx = math.sin(rad);
    final dy = -math.cos(rad);
    return LinearGradient(
      begin: Alignment(-dx, -dy),
      end: Alignment(dx, dy),
      colors: [c1, c2],
    );
  }
}

// ─── 2D Saturation / Value spectrum box ───────────────────────────────────────

class _ColorSpectrumBox extends StatelessWidget {
  final double hue;
  final double saturation;
  final double value;
  final void Function(double saturation, double value) onChanged;

  const _ColorSpectrumBox({
    required this.hue,
    required this.saturation,
    required this.value,
    required this.onChanged,
  });

  void _handlePosition(Offset local, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final s = (local.dx / size.width).clamp(0.0, 1.0);
    final v = 1.0 - (local.dy / size.height).clamp(0.0, 1.0);
    onChanged(s, v);
  }

  @override
  Widget build(BuildContext context) {
    final pureHue = HSVColor.fromAHSV(1.0, hue, 1.0, 1.0).toColor();
    final selected = HSVColor.fromAHSV(1.0, hue, saturation, value).toColor();
    final radius = context.glazeBorderRadius(12);

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, 148);
        return MouseRegion(
          cursor: SystemMouseCursors.precise,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanDown: (d) => _handlePosition(d.localPosition, size),
            onPanUpdate: (d) => _handlePosition(d.localPosition, size),
            child: ClipRRect(
              borderRadius: radius,
              child: SizedBox(
                width: size.width,
                height: size.height,
                child: CustomPaint(
                  painter: _SpectrumPainter(
                    pureHue: pureHue,
                    selected: selected,
                    saturation: saturation,
                    value: value,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SpectrumPainter extends CustomPainter {
  final Color pureHue;
  final Color selected;
  final double saturation;
  final double value;

  const _SpectrumPainter({
    required this.pureHue,
    required this.selected,
    required this.saturation,
    required this.value,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // Horizontal white -> pure hue
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          colors: [Colors.white, pureHue],
        ).createShader(rect),
    );

    // Vertical transparent -> black
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black],
        ).createShader(rect),
    );

    final thumbCenter = Offset(
      saturation.clamp(0.0, 1.0) * size.width,
      (1.0 - value.clamp(0.0, 1.0)) * size.height,
    );

    // Outer dark shadow ring + crisp white ring + color fill
    canvas.drawCircle(
      thumbCenter,
      9.5,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    canvas.drawCircle(thumbCenter, 8, Paint()..color = selected);
    canvas.drawCircle(
      thumbCenter,
      8,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }

  @override
  bool shouldRepaint(covariant _SpectrumPainter old) =>
      old.pureHue != pureHue ||
      old.selected != selected ||
      old.saturation != saturation ||
      old.value != value;
}

// ─── Gradient track slider ────────────────────────────────────────────────────

class _GradientTrackSlider extends StatelessWidget {
  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final Color thumbColor;
  final LinearGradient gradient;
  final ValueChanged<double> onChanged;

  const _GradientTrackSlider({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.thumbColor,
    required this.gradient,
    required this.onChanged,
  });

  void _update(double dx, double width) {
    if (width <= 0) return;
    final t = (dx / width).clamp(0.0, 1.0);
    onChanged(min + t * (max - min));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = max > min ? ((value - min) / (max - min)).clamp(0.0, 1.0) : 0.0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
            const Spacer(),
            Text(
              valueText,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                fontFeatures: const [FontFeature.tabularFigures()],
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            const thumbRadius = 9.0;
            final usable = (width - thumbRadius * 2).clamp(1.0, double.infinity);
            final thumbX = thumbRadius + t * usable;

            return MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragDown: (d) =>
                    _update(d.localPosition.dx - thumbRadius, usable),
                onHorizontalDragUpdate: (d) =>
                    _update(d.localPosition.dx - thumbRadius, usable),
                onTapDown: (d) =>
                    _update(d.localPosition.dx - thumbRadius, usable),
                child: SizedBox(
                  height: 24,
                  width: width,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      Container(
                        height: 12,
                        decoration: BoxDecoration(
                          gradient: gradient,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: cs.outlineVariant.withValues(alpha: 0.45),
                          ),
                        ),
                      ),
                      Positioned(
                        left: thumbX - thumbRadius,
                        child: Container(
                          width: thumbRadius * 2,
                          height: thumbRadius * 2,
                          decoration: BoxDecoration(
                            color: thumbColor,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2.2),
                            boxShadow: const [
                              BoxShadow(
                                color: Colors.black38,
                                blurRadius: 4,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

// ─── Swatch & toggle controls ─────────────────────────────────────────────────

class _ColorSwatchCircle extends StatelessWidget {
  final Color color;
  final bool selected;
  final double size;
  final VoidCallback onTap;

  const _ColorSwatchCircle({
    required this.color,
    required this.selected,
    required this.size,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final checkColor =
        color.computeLuminance() > 0.5 ? Colors.black87 : Colors.white;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: Border.all(
              color: selected
                  ? cs.primary
                  : cs.onSurfaceVariant.withValues(alpha: 0.25),
              width: selected ? 2.2 : 1,
            ),
          ),
          child: selected
              ? Icon(Icons.check_rounded, size: size * 0.48, color: checkColor)
              : null,
        ),
      ),
    );
  }
}

class _AutoSwatchButton extends StatelessWidget {
  final bool selected;
  final String tooltip;
  final VoidCallback onTap;

  const _AutoSwatchButton({
    required this.selected,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: selected
                  ? cs.primary.withValues(alpha: 0.16)
                  : cs.surfaceContainerHighest.withValues(alpha: 0.35),
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? cs.primary : cs.outlineVariant,
                width: selected ? 2 : 1,
              ),
            ),
            child: Icon(
              Icons.auto_awesome,
              size: 16,
              color: selected ? cs.primary : cs.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

class _CustomEditToggleButton extends StatelessWidget {
  final bool open;
  final Color? activeColor;
  final VoidCallback onTap;

  const _CustomEditToggleButton({
    required this.open,
    required this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fill = open && activeColor != null
        ? activeColor!
        : (open
            ? cs.primary.withValues(alpha: 0.16)
            : cs.surfaceContainerHighest.withValues(alpha: 0.35));
    final fg = open && activeColor != null
        ? (activeColor!.computeLuminance() > 0.5 ? Colors.black87 : Colors.white)
        : (open ? cs.primary : cs.onSurfaceVariant);

    return Tooltip(
      message: 'Custom color',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: fill,
              shape: BoxShape.circle,
              border: Border.all(
                color: open ? cs.primary : cs.outlineVariant,
                width: open ? 2 : 1,
              ),
            ),
            child: Icon(Icons.tune_rounded, size: 17, color: fg),
          ),
        ),
      ),
    );
  }
}

class _ChannelModeToggle extends StatelessWidget {
  final bool isHsl;
  final ValueChanged<bool> onChanged;

  const _ChannelModeToggle({required this.isHsl, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => onChanged(true),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 7),
                decoration: BoxDecoration(
                  color: isHsl
                      ? cs.primary.withValues(alpha: 0.15)
                      : Colors.transparent,
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(8),
                  ),
                  border: Border.all(color: cs.outlineVariant),
                ),
                child: Text(
                  'HSL',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: isHsl ? cs.primary : cs.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => onChanged(false),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 7),
                decoration: BoxDecoration(
                  color: !isHsl
                      ? cs.primary.withValues(alpha: 0.15)
                      : Colors.transparent,
                  borderRadius: const BorderRadius.horizontal(
                    right: Radius.circular(8),
                  ),
                  border: Border(
                    top: BorderSide(color: cs.outlineVariant),
                    right: BorderSide(color: cs.outlineVariant),
                    bottom: BorderSide(color: cs.outlineVariant),
                  ),
                ),
                child: Text(
                  'RGB',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: !isHsl ? cs.primary : cs.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Segmented Solid | Gradient toggle shown atop the bubble color picker.
class _ModeToggle extends StatelessWidget {
  final bool isGradient;
  final VoidCallback onSolid;
  final VoidCallback onGradient;

  const _ModeToggle({
    required this.isGradient,
    required this.onSolid,
    required this.onGradient,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: onSolid,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: !isGradient
                      ? cs.primary.withValues(alpha: 0.15)
                      : Colors.transparent,
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(8),
                  ),
                  border: Border.all(color: cs.outlineVariant),
                ),
                child: Text(
                  'theme_mode_solid'.tr(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: !isGradient ? cs.primary : cs.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: onGradient,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: isGradient
                      ? cs.primary.withValues(alpha: 0.15)
                      : Colors.transparent,
                  borderRadius: const BorderRadius.horizontal(
                    right: Radius.circular(8),
                  ),
                  border: Border(
                    top: BorderSide(color: cs.outlineVariant),
                    right: BorderSide(color: cs.outlineVariant),
                    bottom: BorderSide(color: cs.outlineVariant),
                  ),
                ),
                child: Text(
                  'theme_mode_gradient'.tr(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: isGradient ? cs.primary : cs.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AngleDialRow extends StatelessWidget {
  final double angle;
  final ValueChanged<double> onChanged;

  const _AngleDialRow({required this.angle, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        _AngleDial(angle: angle, onChanged: onChanged),
        const SizedBox(width: 14),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'theme_gradient_angle'.tr(),
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 2),
            Text(
              '${angle.round()}°',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
                fontVariations: const [FontVariation('wght', 600)],
                color: cs.onSurface,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _AngleDial extends StatelessWidget {
  static const double size = 60;

  final double angle;
  final ValueChanged<double> onChanged;

  const _AngleDial({required this.angle, required this.onChanged});

  void _update(Offset local) {
    final c = size / 2;
    final dx = local.dx - c;
    final dy = local.dy - c;
    if (dx == 0 && dy == 0) return;
    var deg = math.atan2(dx, -dy) * 180.0 / math.pi;
    if (deg < 0) deg += 360;
    onChanged(deg.roundToDouble());
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTapDown: (d) => _update(d.localPosition),
        onPanStart: (d) => _update(d.localPosition),
        onPanUpdate: (d) => _update(d.localPosition),
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _AngleDialPainter(
              angle: angle,
              ring: cs.outlineVariant,
              fill: cs.surfaceContainerHighest.withValues(alpha: 0.35),
              knob: cs.primary,
            ),
          ),
        ),
      ),
    );
  }
}

class _AngleDialPainter extends CustomPainter {
  final double angle;
  final Color ring;
  final Color fill;
  final Color knob;

  _AngleDialPainter({
    required this.angle,
    required this.ring,
    required this.fill,
    required this.knob,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2 - 7;

    canvas.drawCircle(c, r, Paint()..color = fill);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = ring,
    );

    final rad = angle * math.pi / 180.0;
    final dir = Offset(math.sin(rad), -math.cos(rad));
    final knobCenter = c + dir * r;

    canvas.drawLine(
      c,
      knobCenter,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = knob,
    );
    canvas.drawCircle(c, 3, Paint()..color = knob);
    canvas.drawCircle(knobCenter, 5.5, Paint()..color = knob);
  }

  @override
  bool shouldRepaint(covariant _AngleDialPainter old) =>
      old.angle != angle ||
      old.ring != ring ||
      old.fill != fill ||
      old.knob != knob;
}

class _GradientStopToggle extends StatelessWidget {
  final int activeStop;
  final Color color1;
  final Color color2;
  final ValueChanged<int> onSelect;

  const _GradientStopToggle({
    required this.activeStop,
    required this.color1,
    required this.color2,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _stop(
            context,
            index: 0,
            color: color1,
            label: 'theme_gradient_color_1'.tr(),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _stop(
            context,
            index: 1,
            color: color2,
            label: 'theme_gradient_color_2'.tr(),
          ),
        ),
      ],
    );
  }

  Widget _stop(
    BuildContext context, {
    required int index,
    required Color color,
    required String label,
  }) {
    final cs = Theme.of(context).colorScheme;
    final selected = activeStop == index;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => onSelect(index),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: context.glazeBorderRadius(10),
            border: Border.all(
              color: selected
                  ? cs.primary
                  : cs.outlineVariant.withValues(alpha: 0.6),
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: cs.onSurfaceVariant.withValues(alpha: 0.35),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: selected ? cs.primary : cs.onSurfaceVariant,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PickerIconButton extends StatefulWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final Color iconColor;
  final Color borderColor;
  final Color tintColor;
  final double size;

  const _PickerIconButton({
    required this.icon,
    required this.onTap,
    required this.iconColor,
    required this.borderColor,
    required this.tintColor,
    this.size = 40,
  });

  @override
  State<_PickerIconButton> createState() => _PickerIconButtonState();
}

class _PickerIconButtonState extends State<_PickerIconButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _press;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _press = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 80),
      reverseDuration: const Duration(milliseconds: 140),
    );
    _scale = Tween<double>(begin: 1.0, end: 0.9).animate(
      CurvedAnimation(parent: _press, curve: Curves.easeOut),
    );
  }

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        onTapDown: widget.onTap != null ? (_) => _press.forward() : null,
        onTapUp: widget.onTap != null ? (_) => _press.reverse() : null,
        onTapCancel: widget.onTap != null ? () => _press.reverse() : null,
        child: ScaleTransition(
          scale: _scale,
          child: SizedBox(
            width: widget.size,
            height: widget.size,
            child: GlassSurface(
              borderRadius: BorderRadius.circular(widget.size / 2),
              tint: widget.tintColor,
              border: Border.all(color: widget.borderColor),
              child: Center(
                child: Icon(widget.icon, color: widget.iconColor, size: 19),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
