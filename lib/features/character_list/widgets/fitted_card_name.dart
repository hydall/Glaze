import 'package:flutter/material.dart';

/// Largest font size, stepping down from `style.fontSize` to [minFontSize] in
/// [step]s, at which [name] fits in [maxLines] lines of [maxWidth] without any
/// word being split across lines. Returns [minFontSize] when even that does
/// not fit; the caller then ellipsizes.
///
/// Like [Text], the measurement runs at the ambient [textScaler], so a reader
/// with an enlarged system font gets the same "fits or not" answer the screen
/// shows.
double fitCardNameFontSize({
  required String name,
  required TextStyle style,
  required double maxWidth,
  required int maxLines,
  required double minFontSize,
  required TextDirection textDirection,
  required TextScaler textScaler,
  double step = 0.5,
}) {
  final maxFontSize = style.fontSize ?? 14;
  if (maxWidth <= 0 || !maxWidth.isFinite) return maxFontSize;
  final words = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);

  bool fits(double size) {
    final sized = style.copyWith(fontSize: size);
    final painter = TextPainter(
      text: TextSpan(text: name, style: sized),
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: maxLines,
    )..layout(maxWidth: maxWidth);
    final exceeded = painter.didExceedMaxLines;
    painter.dispose();
    if (exceeded) return false;
    // A single word wider than the line is broken mid-word by the layout,
    // which still "fits" in the line count but reads badly. Count it as not
    // fitting so the size keeps shrinking until the word sits whole.
    for (final word in words) {
      final wordPainter = TextPainter(
        text: TextSpan(text: word, style: sized),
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

  for (var size = maxFontSize; size > minFontSize; size -= step) {
    if (fits(size)) return size;
  }
  return minFontSize;
}

/// A character name on a library grid card: shrinks from the style's font
/// size down to [minFontSize] until it fits in [maxLines] lines, and only
/// past that threshold falls back to an ellipsis.
class FittedCardName extends StatefulWidget {
  final String name;
  final TextStyle style;
  final int maxLines;
  final double minFontSize;

  const FittedCardName({
    super.key,
    required this.name,
    required this.style,
    this.maxLines = 2,
    this.minFontSize = 11,
  });

  @override
  State<FittedCardName> createState() => _FittedCardNameState();
}

class _FittedCardNameState extends State<FittedCardName> {
  // The grid rebuilds cards often (hover, selection, scroll); remember the
  // last answer so the measuring only reruns when something it depends on
  // has changed.
  Object? _cacheKey;
  double _cachedSize = 0;

  double _fontSize({
    required TextStyle style,
    required double maxWidth,
    required TextDirection direction,
    required TextScaler scaler,
  }) {
    final key = Object.hash(
      widget.name,
      style,
      maxWidth,
      direction,
      scaler,
      widget.maxLines,
      widget.minFontSize,
    );
    if (key != _cacheKey) {
      _cacheKey = key;
      _cachedSize = fitCardNameFontSize(
        name: widget.name,
        style: style,
        maxWidth: maxWidth,
        maxLines: widget.maxLines,
        minFontSize: widget.minFontSize,
        textDirection: direction,
        textScaler: scaler,
      );
    }
    return _cachedSize;
  }

  @override
  Widget build(BuildContext context) {
    // Measure with what [Text] really renders: the ambient style merged in.
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = _fontSize(
          style: style,
          maxWidth: constraints.maxWidth,
          direction: Directionality.of(context),
          scaler: MediaQuery.textScalerOf(context),
        );
        return Text(
          widget.name,
          maxLines: widget.maxLines,
          overflow: TextOverflow.ellipsis,
          style: style.copyWith(fontSize: size),
        );
      },
    );
  }
}
