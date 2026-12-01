import 'package:material_ui/material_ui.dart';

/// The app's pages as they stack up (MaterialApp's observers), for
/// [backToCamera].
class RouteStack extends NavigatorObserver {
  RouteStack._();

  static final observer = RouteStack._();

  final _routes = <Route<dynamic>>[];

  /// Routes [backToCamera] took away without an animation (whoever pushed
  /// one asks with [takeQuiet], once).
  final _quiet = <Route<dynamic>>{};

  /// Whether [route] was taken away quietly (and forgets it).
  bool takeQuiet(Route<dynamic> route) => _quiet.remove(route);

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _routes.add(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _routes.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _routes.remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final i = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (newRoute == null) return;
    if (i < 0) {
      _routes.add(newRoute);
    } else {
      _routes[i] = newRoute;
    }
  }
}

/// Back to the camera with only the top screen going: anything between it
/// and the camera (the Corkboard under Event Info, say) is taken away
/// first, without its own animation, so two screens never slide off at
/// once.
void backToCamera(BuildContext context) {
  final nav = Navigator.of(context);
  final routes = RouteStack.observer._routes;
  if (routes.length > 2) {
    for (final r in routes.sublist(1, routes.length - 1).toList()) {
      if (r.navigator != nav || !r.isActive) continue;
      RouteStack.observer._quiet.add(r);
      nav.removeRoute(r);
    }
  }
  nav.popUntil((r) => r.isFirst);
}
