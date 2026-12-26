import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether a sheet, dialog or menu is open over the app's pages.
///
/// The chat needs to know: it sits in a nested navigator, so its own route
/// stays current while a sheet opens on the root one.
class PopupRoutes extends ValueNotifier<bool> {
  PopupRoutes() : super(false);

  final Set<Route<dynamic>> _open = {};

  /// One observer per navigator: Flutter does not let navigators share one.
  NavigatorObserver observer() => _PopupRouteObserver(this);

  void _opened(Route<dynamic>? route) {
    if (route is! PopupRoute) return;
    _open.add(route);
    value = true;
  }

  void _closed(Route<dynamic>? route) {
    if (route == null || !_open.remove(route)) return;
    value = _open.isNotEmpty;
  }
}

class _PopupRouteObserver extends NavigatorObserver {
  _PopupRouteObserver(this._routes);

  final PopupRoutes _routes;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes._opened(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes._closed(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes._closed(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _routes._opened(newRoute);
    _routes._closed(oldRoute);
  }
}

final popupRoutesProvider = Provider<PopupRoutes>((ref) {
  final routes = PopupRoutes();
  ref.onDispose(routes.dispose);
  return routes;
});
