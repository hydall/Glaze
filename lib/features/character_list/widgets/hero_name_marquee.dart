import 'package:flutter/material.dart';

/// Space between the end of the name and the start of its next copy on the
/// ticker tape.
const kHeroMarqueeGap = 48.0;

/// How long the name rests at its start position before each pass.
const kHeroMarqueeHold = Duration(milliseconds: 1600);

/// Scroll speed, in logical pixels per second. Slow enough to read.
const kHeroMarqueeSpeed = 40.0;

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

/// The character's name over the hero image, on one line.
///
/// A name that fits between the [inset]s just sits there. A longer one runs
/// as a ticker tape across the full width of the hero: it rests at the inset,
/// then slides off the leading edge of the screen while its next copy comes in
/// from the trailing edge, so no part of the name is ever cut at the inset
/// padding — only at the screen edges, where it scrolls out of view.
///
/// The widget expects the full hero width and applies [inset] itself.
class HeroNameMarquee extends StatefulWidget {
  final String name;
  final TextStyle style;
  final double inset;

  const HeroNameMarquee({
    super.key,
    required this.name,
    required this.style,
    this.inset = 16,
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
  void dispose() {
    _ticker.dispose();
    _elapsedMs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    final direction = Directionality.of(context);
    final inset = widget.inset;
    // A reader who has asked the platform to reduce motion gets the name
    // wrapped instead. Battery Saver is deliberately *not* consulted: it
    // defaults to on, and this ticker only runs while a sheet whose name
    // actually overflows is on screen.
    final animate = !MediaQuery.disableAnimationsOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final line = measureHeroNameLine(
          name: widget.name,
          style: style,
          textDirection: direction,
          textScaler: MediaQuery.textScalerOf(context),
        );
        final available = constraints.maxWidth - inset * 2;

        if (line.width <= available || !animate) {
          _setTicking(false);
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            child: Text(
              widget.name,
              style: style,
              maxLines: animate ? 1 : 3,
              overflow: TextOverflow.ellipsis,
            ),
          );
        }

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
            Text(widget.name, style: style, maxLines: 1, softWrap: false),
          ],
        );

        return SizedBox(
          width: constraints.maxWidth,
          height: line.height,
          child: ClipRect(
            // Clip only the sides: the text shadow above and below the line
            // stays whole.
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
