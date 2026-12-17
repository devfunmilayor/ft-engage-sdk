import 'package:flutter/widgets.dart';

import '../ft_engage.dart';
import 'screen_inference.dart';

String? _routeName(Route<dynamic> route) {
  final named = route.settings.name;
  return named != null && named.isNotEmpty ? named : screenKeyName(route);
}

class EngageNavigatorObserver extends NavigatorObserver {
  EngageNavigatorObserver(
    this.engage, {
    String? Function(Route<dynamic>)? nameOf,
  }) : _nameOf = nameOf ?? _routeName;

  final FtEngage engage;
  final String? Function(Route<dynamic>) _nameOf;

  void _show(Route<dynamic>? route) {
    engage.navigationEpoch += 1;
    if (route == null || route is PopupRoute) return;
    final name = _nameOf(route);
    if (name != null) {
      engage.screen(name);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!route.isActive) return;
      final inferred = inferScreenName(route);
      if (inferred != null) engage.screen(inferred);
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _show(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _show(newRoute);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _show(previousRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _show(previousRoute);
}
