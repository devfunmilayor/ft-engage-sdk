import 'package:flutter/widgets.dart';

const _plumbing = {
  'Builder',
  'StatefulBuilder',
  'LayoutBuilder',
  'ValueListenableBuilder',
  'ListenableBuilder',
  'AnimatedBuilder',
  'Semantics',
  'Offstage',
  'FocusScope',
  'FocusTraversalGroup',
  'PrimaryScrollController',
  'RepaintBoundary',
  'Directionality',
  'Theme',
  'MediaQuery',
  'Material',
  'Scaffold',
  'Navigator',
  'Padding',
  'Align',
  'Container',
  'SizedBox',
  'Center',
  'Opacity',
  'Visibility',
  'IgnorePointer',
  'Actions',
  'Shortcuts',
  'Focus',
  'Listener',
  'GestureDetector',
  'ColoredBox',
  'DecoratedBox',
  'DefaultTextStyle',
  'AnnotatedRegion',
  'SafeArea',
  'KeyedSubtree',
  'Consumer',
  'Provider',
  'InheritedProvider',
};

bool _plumbingName(String name) =>
    name.startsWith('_') ||
    _plumbing.contains(name) ||
    name.endsWith('Transition') ||
    name.endsWith('Scope') ||
    name.endsWith('Provider') ||
    name.endsWith('Observer') ||
    name.endsWith('Boundary') ||
    name.contains('<');

String? screenKeyName(Route<dynamic> route) {
  final settings = route.settings;
  if (settings is! Page) return null;
  final key = settings.key;
  if (key is ValueKey && key.value is String) {
    final text = (key.value as String).trim();
    return text.isEmpty ? null : text;
  }
  return null;
}

/// The class name of the first page widget below a route, for apps that name
/// neither their routes nor their pages. A real screen name beats none.
String? inferScreenName(Route<dynamic> route) {
  final context = route is ModalRoute ? route.subtreeContext : null;
  if (context == null) return null;
  String? found;
  var visited = 0;
  void walk(Element element, int depth) {
    if (found != null || depth > 24 || visited > 400) return;
    visited += 1;
    final widget = element.widget;
    if (widget is StatelessWidget || widget is StatefulWidget) {
      final name = widget.runtimeType.toString();
      if (!_plumbingName(name)) {
        found = name;
        return;
      }
    }
    element.visitChildren((child) => walk(child, depth + 1));
  }

  (context as Element).visitChildren((child) => walk(child, 0));
  return found;
}
