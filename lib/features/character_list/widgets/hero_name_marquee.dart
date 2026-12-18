import 'package:flutter/material.dart';

import 'fitted_card_name.dart';

/// Space between the end of the name and the start of its next copy on the
/// ticker tape.
const kHeroMarqueeGap = 48.0;

/// How long the name rests at its start position before each pass.
const kHeroMarqueeHold = Duration(milliseconds: 1600);

/// Scroll speed, in logical pixels per second. Slow enough to read.
const kHeroMarqueeSpeed = 40.0;

/// Above this effective text scale, disable forced horizontal marquee motion
/// and wrap the name cleanly without clipping.
const kHeroMarqueeMaxTextScale = 1.35;

/// Width and height of [name] laid out on a single line, measured with the
/// rendered style and text scale (a bare [TextPainter] would ignore the
/// ambient [DefaultTextStyle] and the accessibility scale [Text] applies).
Size measureHeroNameLine({
  required String name,
  required TextStyle style,
  required TextDirection textDirection,
  required TextScaler textScaler,
}) {
  final painter = TextPainter(
    text: TextSpan(text: name, style: style),
    textDirection: textDirection,
    textScaler: textScaler,
    maxLines: 1,
  )..layout();
  final size = painter.size;
  painter.dispose();
  return size;
}

/// Whether [name] fits statically inside [maxWidth] within [maxLines] lines
/// without exceeding [maxLines] or splitting any space-delimited word mid-word.
bool heroNameFitsStatic({
  required String name,
  required TextStyle style,
  required double maxWidth,
  required int maxLines,
  required TextDirection textDirection,
  required TextScaler textScaler,
}) {
  if (maxWidth <= 0 || !maxWidth.isFinite) return true;
  if (maxLines <= 1) {
    return measureHeroNameLine(
          name: name,
          style: style,
          textDirection: textDirection,
          textScaler: textScaler,
        ).width <=
        maxWidth;
  }

  final painter = TextPainter(
    text: TextSpan(text: name, style: style),
    textDirection: textDirection,
    textScaler: textScaler,
    maxLines: maxLines,
  )..layout(maxWidth: maxWidth);
  final exceeded = painter.didExceedMaxLines;
  painter.dispose();
  if (exceeded) return false;

  final words = name.split(RegExp(r'\s+')).where(shouldKeepWordWhole);
  for (final word in words) {
    final wordPainter = TextPainter(
      text: TextSpan(text: word, style: style),
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final tooWide = wordPainter.width > maxWidth;
    wordPainter.dispose();
    if (tooWide) return false;
  }
  return true;
}

/// How far the tape has moved after [elapsedMs]: held at the start for
/// [holdMs], then moved by [distance] over [scrollMs], at which point the next
/// copy of the name sits exactly where the first one started, and the loop
/// begins again. Returns 0 to [distance].
double heroMarqueeOffset({
  required double elapsedMs,
  required double distance,
  required double holdMs,
  required double scrollMs,
}) {
  if (distance <= 0 || scrollMs <= 0) return 0;
  final t = elapsedMs % (holdMs + scrollMs);
  if (t < holdMs) return 0;
  return distance * ((t - holdMs) / scrollMs);
}

/// A character's hero name that stays static when it fits and runs as a
/// horizontal ticker tape when it overflows.
///
/// Adapted from upstream `hydall/Glaze` #919 (`65652ab9`) for Glaze-R's K4
/// single-page profile:
/// - Names that fit within [staticMaxLines] without awkward mid-word splits
///   stay calm and static.
/// - Longer or unbroken names run as a looping horizontal ticker tape (respects
///   LTR and RTL reading order) while excluding the duplicate loop copy from
///   semantics so screen readers announce the full name once.
/// - Reduced motion (`MediaQuery.disableAnimationsOf`) and enlarged text
///   (`> kHeroMarqueeMaxTextScale`) disable forced animation and wrap cleanly
///   up to [reducedMotionMaxLines] (unbounded when `null`).
class HeroNameMarquee extends StatefulWidget {
  final String name;
  final TextStyle style;
  final double inset;
  final int staticMaxLines;
  final int? reducedMotionMaxLines;

  const HeroNameMarquee({
    super.key,
    required this.name,
    required this.style,
    this.inset = 16,
    this.staticMaxLines = 1,
    this.reducedMotionMaxLines = 3,
  });

  @override
  State<HeroNameMarquee> createState() => _HeroNameMarqueeState();
}

class _HeroNameMarqueeState extends State<HeroNameMarquee>
    with SingleTickerProviderStateMixin {
  late final _ticker = createTicker(_onTick);

  /// Milliseconds since the ticker started. A plain notifier rather than
  /// setState: the offset changes every frame and nothing else in the hero
  /// needs to rebuild for it.
  final ValueNotifier<double> _elapsedMs = ValueNotifier(0);

  void _onTick(Duration elapsed) {
    _elapsedMs.value = elapsed.inMicroseconds / 1000.0;
  }

  /// Whether the name is long enough to scroll is known only once it has been
  /// laid out, so the ticker is started (and stopped again) after the frame
  /// that measured it rather than from [initState].
  void _setTicking(bool ticking) {
    if (ticking == _ticker.isActive) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ticking == _ticker.isActive) return;
      if (ticking) {
        _ticker.start();
      } else {
        _ticker.stop();
        _elapsedMs.value = 0;
      }
    });
  }

  @override
  void didUpdateWidget(HeroNameMarquee oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.name != widget.name) {
      _elapsedMs.value = 0;
      if (_ticker.isActive) {
        _ticker.stop();
        _ticker.start();
      }
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _elapsedMs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    final direction = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final inset = widget.inset;
    final baseSize = style.fontSize ?? 14.0;
    final effectiveScale = baseSize > 0
        ? textScaler.scale(baseSize) / baseSize
        : 1.0;
    // Respect reduced motion and large accessibility text scales without
    // clipping or forcing horizontal animation.
    final allowMotion =
        !MediaQuery.disableAnimationsOf(context) &&
        effectiveScale <= kHeroMarqueeMaxTextScale;

    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth - inset * 2;
        if (!available.isFinite || available <= 0) {
          _setTicking(false);
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            child: Text(widget.name, style: style),
          );
        }

        final fitsStatic = heroNameFitsStatic(
          name: widget.name,
          style: style,
          maxWidth: available,
          maxLines: widget.staticMaxLines,
          textDirection: direction,
          textScaler: textScaler,
        );

        if (fitsStatic || !allowMotion) {
          _setTicking(false);
          final maxLines = fitsStatic
              ? widget.staticMaxLines
              : widget.reducedMotionMaxLines;
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            child: Text(
              widget.name,
              style: style,
              maxLines: maxLines,
              overflow: maxLines == null
                  ? TextOverflow.visible
                  : TextOverflow.ellipsis,
            ),
          );
        }

        final line = measureHeroNameLine(
          name: widget.name,
          style: style,
          textDirection: direction,
          textScaler: textScaler,
        );
        _setTicking(true);
        final distance = line.width + kHeroMarqueeGap;
        final scrollMs = distance / kHeroMarqueeSpeed * 1000.0;
        final holdMs = kHeroMarqueeHold.inMilliseconds.toDouble();
        // Leading-to-trailing reading order decides which way the tape runs.
        final sign = direction == TextDirection.ltr ? -1.0 : 1.0;

        final tape = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.name, style: style, maxLines: 1, softWrap: false),
            const SizedBox(width: kHeroMarqueeGap),
            // Keep screen readers from announcing the looped copy twice.
            ExcludeSemantics(
              child: Text(
                widget.name,
                style: style,
                maxLines: 1,
                softWrap: false,
              ),
            ),
          ],
        );

        return SizedBox(
          width: constraints.maxWidth,
          height: line.height,
          child: ClipRect(
            // Clip only the sides: ascenders, descenders, diacritics and text
            // shadows above and below the line stay whole.
            clipper: const _HorizontalClipper(),
            child: OverflowBox(
              alignment: AlignmentDirectional.centerStart,
              minWidth: 0,
              maxWidth: double.infinity,
              child: Padding(
                padding: EdgeInsetsDirectional.only(start: inset),
                child: ValueListenableBuilder<double>(
                  valueListenable: _elapsedMs,
                  child: tape,
                  builder: (context, elapsed, child) => Transform.translate(
                    offset: Offset(
                      sign *
                          heroMarqueeOffset(
                            elapsedMs: elapsed,
                            distance: distance,
                            holdMs: holdMs,
                            scrollMs: scrollMs,
                          ),
                      0,
                    ),
                    child: child,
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

class _HorizontalClipper extends CustomClipper<Rect> {
  const _HorizontalClipper();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, -size.height, size.width, size.height * 2);

  @override
  bool shouldReclip(_HorizontalClipper oldClipper) => false;
}
