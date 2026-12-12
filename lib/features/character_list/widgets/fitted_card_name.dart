import 'package:flutter/material.dart';

/// Font size for a card name, working in [step]s from the base
/// `style.fontSize` both ways:
///
/// - A short name that sits on one line at the base size grows, up to
///   [growFontSize], while it still sits on one line.
/// - A long one shrinks, down to [minFontSize], until it fits in [maxLines]
///   lines of [maxWidth] without any word being split across lines. Past that
///   floor it stays at [minFontSize] and the caller ellipsizes.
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
  double? growFontSize,
  double step = 0.5,
}) {
  final baseFontSize = style.fontSize ?? 14;
  if (maxWidth <= 0 || !maxWidth.isFinite) return baseFontSize;
  final words = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);

  bool fitsOneLine(double size) {
    final painter = TextPainter(
      text: TextSpan(
        text: name,
        style: style.copyWith(fontSize: size),
      ),
      textDirection: textDirection,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final fits = painter.width <= maxWidth;
    painter.dispose();
    return fits;
  }

  final grow = growFontSize ?? baseFontSize;
  if (grow > baseFontSize && fitsOneLine(baseFontSize)) {
    var size = baseFontSize;
    while (size + step <= grow && fitsOneLine(size + step)) {
      size += step;
    }
    return size;
  }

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

  for (var size = baseFontSize; size > minFontSize; size -= step) {
    if (fits(size)) return size;
  }
  return minFontSize;
}

/// A character name on a library grid card. A short name grows from the
/// style's font size up to [growFontSize] while it stays on one line; a long
/// one shrinks down to [minFontSize] until it fits in [maxLines] lines, and
/// only past that threshold falls back to an ellipsis.
class FittedCardName extends StatefulWidget {
  final String name;
  final TextStyle style;
  final int maxLines;
  final double minFontSize;
  final double growFontSize;

  const FittedCardName({
    super.key,
    required this.name,
    required this.style,
    this.maxLines = 2,
    this.minFontSize = 11,
    this.growFontSize = 20,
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
      widget.growFontSize,
    );
    if (key != _cacheKey) {
      _cacheKey = key;
      _cachedSize = fitCardNameFontSize(
        name: widget.name,
        style: style,
        maxWidth: maxWidth,
        maxLines: widget.maxLines,
        minFontSize: widget.minFontSize,
        growFontSize: widget.growFontSize,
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
