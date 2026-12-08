import 'dart:io';
import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/banner_crop.dart';
import '../theme/theme_preset.dart';
import 'glaze_bottom_sheet.dart';

/// Interactive bottom sheet for adjusting a character's portrait banner
/// framing (focal point + zoom).
///
/// The preview frame height mirrors `112px * avatarScale` so the cropper
/// matches the user's current Avatar size setting. Supports 1-finger / mouse
/// drag to pan, pinch-to-zoom, mouse wheel zoom, and the zoom slider.
/// Returns the saved [BannerCrop] or `null` when dismissed without saving.
class BannerCropSheet extends StatefulWidget {
  const BannerCropSheet({
    super.key,
    required this.imagePath,
    required this.characterName,
    required this.initialCrop,
    required this.avatarScale,
    this.borderRadius = 18.0,
  });

  final String imagePath;
  final String characterName;
  final BannerCrop initialCrop;
  final double avatarScale;
  final double borderRadius;

  static Future<BannerCrop?> show(
    BuildContext context, {
    required String imagePath,
    required String characterName,
    required BannerCrop initialCrop,
    required double avatarScale,
    double borderRadius = 18.0,
  }) {
    return GlazeBottomSheet.show<BannerCrop>(
      context,
      title: 'banner_crop_title'.tr(),
      locked: true,
      child: BannerCropSheet(
        imagePath: imagePath,
        characterName: characterName,
        initialCrop: initialCrop,
        avatarScale: avatarScale,
        borderRadius: borderRadius,
      ),
    );
  }

  @override
  State<BannerCropSheet> createState() => _BannerCropSheetState();
}

class _BannerCropSheetState extends State<BannerCropSheet> {
  late BannerCrop _crop = widget.initialCrop;
  late final FileImage _imageProvider = FileImage(File(widget.imagePath));
  bool _dragging = false;
  double _scaleStartZoom = BannerCrop.defaultZoom;

  void _onScaleStart(ScaleStartDetails details) {
    _scaleStartZoom = _crop.zoom;
    setState(() => _dragging = true);
  }

  void _onScaleUpdate(ScaleUpdateDetails details, Size boxSize) {
    if (boxSize.width <= 0 || boxSize.height <= 0) return;
    final nextZoom = details.pointerCount > 1
        ? (_scaleStartZoom * details.scale).clamp(
            BannerCrop.minZoom,
            BannerCrop.maxZoom,
          )
        : _crop.zoom;
    // Direct manipulation: dragging right pulls the photo right (focal point
    // moves left). Floor the pan denominator so small banner heights stay
    // controllable instead of twitching edge-to-edge.
    final panW = math.max(boxSize.width, 180.0) * nextZoom;
    final panH = math.max(boxSize.height, 140.0) * nextZoom;
    final dx = -details.focalPointDelta.dx / panW;
    final dy = -details.focalPointDelta.dy / panH;
    setState(() {
      _crop = _crop.copyWith(
        x: _crop.x + dx,
        y: _crop.y + dy,
        zoom: nextZoom,
      );
    });
  }

  void _onScaleEnd(ScaleEndDetails details) {
    setState(() => _dragging = false);
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      final step = event.scrollDelta.dy < 0 ? 0.1 : -0.1;
      final nextZoom = (_crop.zoom + step).clamp(
        BannerCrop.minZoom,
        BannerCrop.maxZoom,
      );
      if (nextZoom == _crop.zoom) return;
      setState(() => _crop = _crop.copyWith(zoom: nextZoom));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final maxBannerH = math.max(96.0, MediaQuery.sizeOf(context).height * 0.42);
    final bannerHeight =
        (112.0 * widget.avatarScale.clamp(kMinAvatarScale, kMaxAvatarScale))
            .clamp(56.0, math.min(280.0, maxBannerH))
            .toDouble();
    final radius = widget.borderRadius.clamp(0.0, 20.0);
    final alignment = Alignment(_crop.x * 2 - 1, _crop.y * 2 - 1);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'banner_crop_hint'.tr(),
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final boxSize = Size(constraints.maxWidth, bannerHeight);
              return Listener(
                onPointerSignal: _onPointerSignal,
                child: MouseRegion(
                  cursor: _dragging
                      ? SystemMouseCursors.grabbing
                      : SystemMouseCursors.grab,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onScaleStart: _onScaleStart,
                    onScaleUpdate: (d) => _onScaleUpdate(d, boxSize),
                    onScaleEnd: _onScaleEnd,
                    child: Container(
                      height: bannerHeight,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(radius),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.16),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.22),
                            blurRadius: 12,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Transform.scale(
                            scale: _crop.zoom,
                            alignment: alignment,
                            child: Image(
                              image: _imageProvider,
                              fit: BoxFit.cover,
                              alignment: alignment,
                              gaplessPlayback: true,
                              errorBuilder: (_, _, _) => ColoredBox(
                                color: cs.surfaceContainerHighest,
                                child: Icon(
                                  Icons.broken_image_outlined,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                          // Mirrors the WebView banner's bottom fade scrim.
                          IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  stops: const [0.0, 0.48, 1.0],
                                  colors: [
                                    cs.surface.withValues(alpha: 0.04),
                                    cs.surface.withValues(alpha: 0.22),
                                    cs.surface.withValues(alpha: 0.88),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          // Subtle framing grid while dragging.
                          IgnorePointer(
                            child: AnimatedOpacity(
                              opacity: _dragging ? 1.0 : 0.0,
                              duration: const Duration(milliseconds: 140),
                              child: CustomPaint(
                                painter: _FramingGridPainter(
                                  color: Colors.white.withValues(alpha: 0.28),
                                ),
                              ),
                            ),
                          ),
                          // Live character name overlay at bottom-left.
                          IgnorePointer(
                            child: Align(
                              alignment: Alignment.bottomLeft,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                child: Text(
                                  widget.characterName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: cs.onSurface,
                                    shadows: [
                                      Shadow(
                                        blurRadius: 6,
                                        color: cs.surface.withValues(
                                          alpha: 0.55,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Icon(Icons.zoom_in_rounded, size: 18, color: cs.onSurfaceVariant),
              const SizedBox(width: 8),
              Text(
                'banner_crop_zoom'.tr(),
                style: TextStyle(fontSize: 13, color: cs.onSurface),
              ),
              Expanded(
                child: Slider(
                  value: _crop.zoom,
                  min: BannerCrop.minZoom,
                  max: BannerCrop.maxZoom,
                  divisions: 40,
                  onChanged: (v) => setState(() {
                    _crop = _crop.copyWith(zoom: v);
                  }),
                ),
              ),
              SizedBox(
                width: 42,
                child: Text(
                  '${_crop.zoom.toStringAsFixed(2)}x',
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              TextButton.icon(
                onPressed: _crop.isDefault
                    ? null
                    : () => setState(() => _crop = BannerCrop.initial),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text('btn_reset'.tr()),
              ),
              const Spacer(),
              TextButton(
                onPressed: () =>
                    Navigator.of(context, rootNavigator: true).pop(),
                child: Text('btn_cancel'.tr()),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () =>
                    Navigator.of(context, rootNavigator: true).pop(_crop),
                child: Text('btn_save'.tr()),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FramingGridPainter extends CustomPainter {
  const _FramingGridPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 0.75;
    for (final frac in const [1 / 3, 2 / 3]) {
      final x = size.width * frac;
      final y = size.height * frac;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_FramingGridPainter oldDelegate) =>
      oldDelegate.color != color;
}
