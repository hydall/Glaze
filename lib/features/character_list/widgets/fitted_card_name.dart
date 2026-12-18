import 'package:flutter/material.dart';

/// Scripts that wrap naturally between characters without spaces (CJK, Kana,
/// Thai). Space-delimited word checks should not treat a full phrase in these
/// scripts as one indivisible word.
final _nonSpaceDelimitedScript = RegExp(
  r'[\u3040-\u30FF\u3400-\u4DBF\u4E00-\u9FFF\uF900-\uFAFF\u0E00-\u0E7F]',
);

/// Whether [word] should be checked as an indivisible token that must not break
/// mid-word across lines.
bool shouldKeepWordWhole(String word) =>
    word.isNotEmpty && !_nonSpaceDelimitedScript.hasMatch(word);

/// Font size for a card name, working in [step]s from the base
/// `style.fontSize`:
///
/// - When [growFontSize] is set above `style.fontSize`, a short name that sits
///   on one line at the base size grows up to [growFontSize] while it stays on
///   one line. When omitted (the Glaze-R K3 cover grid default), short names
///   keep their base size.
/// - A long or unbroken name shrinks, down to [minFontSize], until it fits in
///   [maxLines] lines of [maxWidth] without any space-delimited word being
///   split mid-word. Past that floor it stays at [minFontSize] and the caller
///   ellipsizes.
///
/// Adapted from upstream `hydall/Glaze` #919 (`65652ab9`) for Glaze-R's K3
/// cover grid.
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
  if (maxWidth <= 0 || !maxWidth.isFinite || step <= 0) return baseFontSize;

  final words = name
      .split(RegExp(r'\s+'))
      .where(shouldKeepWordWhole)
      .toList(growable: false);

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

  if (minFontSize >= baseFontSize) return baseFontSize;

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
    // A single space-delimited word wider than the line is broken mid-word by
    // the layout, which still "fits" in the line count but reads badly. Count
    // it as not fitting so the size keeps shrinking until the word sits whole.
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

/// A character name on a library cover card.
///
/// Short names keep `style.fontSize` (unless [growFontSize] is explicitly set);
/// long or unbroken names shrink down to [minFontSize] until they fit in
/// [maxLines] lines without awkward mid-word splits, and only past that floor
/// fall back to an ellipsis.
class FittedCardName extends StatefulWidget {
  final String name;
  final TextStyle style;
  final int maxLines;
  final double minFontSize;
  final double? growFontSize;

  const FittedCardName({
    super.key,
    required this.name,
    required this.style,
    this.maxLines = 2,
    this.minFontSize = 11,
    this.growFontSize,
  });

  @override
  State<FittedCardName> createState() => _FittedCardNameState();
}

class _FittedCardNameState extends State<FittedCardName> {
  // The grid rebuilds cards often (hover, selection, scroll); remember the
  // last answer so measuring only reruns when an input changes.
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
