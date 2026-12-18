import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rfw/rfw.dart';

import '../../../features/catalog/catalog_provider.dart';
import '../../../features/catalog/widgets/catalog_grid.dart';

/// The `glaze` widgets that put Glaze's character catalog — the Discover tab
/// of the Characters screen — on a theme's own page (glaze_widget_catalog.dart
/// lists them all):
///
/// | Widget | Arguments |
/// |--------|-----------|
/// | `Catalog` | `query`, `top`, `bottom` : the catalog with its own controls (source, filters, sort), scrolling under a `top` gap and over a `bottom` one; `query` is what to search for, sent 400 ms after it stops changing |
final Map<String, LocalWidgetBuilder> glazeCatalogWidgets = {
  'Catalog': (context, source) => _Catalog(
    query: source.v<String>(['query']) ?? '',
    top: source.v<double>(['top']) ?? 0,
    bottom: source.v<double>(['bottom']) ?? 16,
  ),
};

class _Catalog extends ConsumerStatefulWidget {
  const _Catalog({
    required this.query,
    required this.top,
    required this.bottom,
  });

  final String query;
  final double top;
  final double bottom;

  @override
  ConsumerState<_Catalog> createState() => _CatalogState();
}

class _CatalogState extends ConsumerState<_Catalog> {
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    // A query left over from the last visit, or from the Characters screen's
    // own Discover tab, gives way to what this page's field holds.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _apply(widget.query);
    });
  }

  @override
  void didUpdateWidget(_Catalog old) {
    super.didUpdateWidget(old);
    if (old.query == widget.query) return;
    _debounce?.cancel();
    final query = widget.query;
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted) _apply(query);
    });
  }

  void _apply(String query) {
    final state = ref.read(catalogProvider);
    // Chub's Timeline feed takes no query.
    if (state.chubTimelineActive) return;
    final trimmed = query.trim();
    if (state.query == trimmed) return;
    final notifier = ref.read(catalogProvider.notifier);
    notifier.setQuery(trimmed);
    notifier.search(reset: true);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CatalogGrid(topPadding: widget.top, bottomPadding: widget.bottom);
}
