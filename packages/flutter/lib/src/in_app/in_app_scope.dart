import 'package:flutter/widgets.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'engage_design.dart';
import 'in_app_card.dart' show InAppStyle;

/// What `EngageInApp` was given, so the slots under it need not be told again.
class InAppScope extends InheritedWidget {
  const InAppScope({
    super.key,
    required this.onEngageAction,
    required this.legacy,
    required this.style,
    required this.design,
    required super.child,
  });

  final EngageActionHandler? onEngageAction;
  final void Function(Uri link)? legacy;
  final InAppStyle style;
  final EngageDesign? design;

  static InAppScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<InAppScope>();

  @override
  bool updateShouldNotify(InAppScope old) =>
      style != old.style || design != old.design;
}
