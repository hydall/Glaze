/// Non-destructive focal point and zoom for a character's chat portrait banner.
///
/// Stored per character under `Character.extensions[extensionKey]` so the
/// original avatar file stays untouched for cards, full-screen viewing, and
/// SillyTavern V2 PNG export.
class BannerCrop {
  const BannerCrop({
    this.x = defaultX,
    this.y = defaultY,
    this.zoom = defaultZoom,
  });

  static const String extensionKey = 'glaze_banner_crop';
  static const double defaultX = 0.5;
  static const double defaultY = 0.22;
  static const double defaultZoom = 1.0;
  static const double minZoom = 1.0;
  static const double maxZoom = 3.0;

  static const BannerCrop initial = BannerCrop();

  /// Horizontal focal point in `[0.0, 1.0]` (`0` = left edge, `1` = right edge).
  final double x;

  /// Vertical focal point in `[0.0, 1.0]` (`0` = top edge, `1` = bottom edge).
  final double y;

  /// Scale factor in `[minZoom, maxZoom]` applied around `(x, y)`.
  final double zoom;

  bool get isDefault =>
      (x - defaultX).abs() < 0.001 &&
      (y - defaultY).abs() < 0.001 &&
      (zoom - defaultZoom).abs() < 0.001;

  /// CSS `object-position` / `transform-origin` string, e.g. `'50.0% 22.0%'`.
  String get cssPosition =>
      '${(x.clamp(0.0, 1.0) * 100).toStringAsFixed(1)}% '
      '${(y.clamp(0.0, 1.0) * 100).toStringAsFixed(1)}%';

  /// CSS scale factor string, e.g. `'1.50'`.
  String get cssZoom => zoom.clamp(minZoom, maxZoom).toStringAsFixed(2);

  BannerCrop copyWith({double? x, double? y, double? zoom}) => BannerCrop(
    x: (x ?? this.x).clamp(0.0, 1.0),
    y: (y ?? this.y).clamp(0.0, 1.0),
    zoom: (zoom ?? this.zoom).clamp(minZoom, maxZoom),
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'x': double.parse(x.clamp(0.0, 1.0).toStringAsFixed(4)),
    'y': double.parse(y.clamp(0.0, 1.0).toStringAsFixed(4)),
    'zoom': double.parse(zoom.clamp(minZoom, maxZoom).toStringAsFixed(3)),
  };

  /// Reads a saved crop from `Character.extensions`, falling back to [initial].
  static BannerCrop fromExtensions(Map<String, dynamic>? extensions) {
    final raw = extensions?[extensionKey];
    if (raw is! Map) return initial;
    final x = _readDouble(raw['x'], defaultX).clamp(0.0, 1.0);
    final y = _readDouble(raw['y'], defaultY).clamp(0.0, 1.0);
    final zoom = _readDouble(raw['zoom'], defaultZoom).clamp(minZoom, maxZoom);
    return BannerCrop(x: x, y: y, zoom: zoom);
  }

  /// Writes [crop] into a copy of [extensions] (or removes the key if default).
  static Map<String, dynamic> writeToExtensions(
    Map<String, dynamic> extensions,
    BannerCrop crop,
  ) {
    final next = Map<String, dynamic>.from(extensions);
    if (crop.isDefault) {
      next.remove(extensionKey);
    } else {
      next[extensionKey] = crop.toJson();
    }
    return next;
  }

  static double _readDouble(Object? raw, double fallback) {
    if (raw is num && raw.isFinite) return raw.toDouble();
    if (raw is String) {
      final parsed = double.tryParse(raw);
      if (parsed != null && parsed.isFinite) return parsed;
    }
    return fallback;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BannerCrop &&
          other.x == x &&
          other.y == y &&
          other.zoom == zoom;

  @override
  int get hashCode => Object.hash(x, y, zoom);

  @override
  String toString() => 'BannerCrop(x: $x, y: $y, zoom: $zoom)';
}
