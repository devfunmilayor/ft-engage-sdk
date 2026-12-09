import 'dart:async';

import 'package:flutter/services.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import '../ft_engage.dart';
import '../push_source.dart';

/// Runs the actions of a button, image or hotspot in the order the console set.
///
/// Your app's handler is asked first about screens, links, the chat and push
/// permission. Closing, paging, copying and tracking are done here.
class InAppActionRunner {
  InAppActionRunner({
    required this.engage,
    required this.message,
    required this.onClose,
    required this.onPage,
    this.handler,
    this.legacy,
  });

  final FtEngage engage;
  final InAppMessage message;
  final EngageActionHandler? handler;

  /// The older `onAction(Uri)` callback, still called for links and screens
  /// when no [handler] takes them.
  final void Function(Uri link)? legacy;
  final VoidCallback onClose;
  final void Function(int page) onPage;

  /// What happened: whether the message should close, and whether the person
  /// did something more than close it.
  Future<({bool close, bool acted})> run(List<EngageAction> actions) async {
    var close = !actions.any((a) => a.type == EngageActionType.page);
    var acted = false;
    for (final a in actions) {
      switch (a.type) {
        case EngageActionType.close:
          close = true;
        case EngageActionType.page:
          onPage(a.page ?? 0);
        case EngageActionType.copy:
          acted = true;
          await Clipboard.setData(ClipboardData(text: a.value ?? ''));
        case EngageActionType.track:
          acted = true;
          unawaited(
            engage
                .track(a.event!, props: {'message': message.id})
                .catchError((Object _) {}),
          );
        case EngageActionType.openScreen ||
            EngageActionType.openUrl ||
            EngageActionType.deepLink ||
            EngageActionType.openChat ||
            EngageActionType.pushPermission:
          acted = true;
          await _forApp(a);
      }
    }
    return (close: close, acted: acted);
  }

  Future<void> _forApp(EngageAction a) async {
    var handled = false;
    try {
      handled = await handler?.call(a) ?? false;
    } on Object {
      handled = false;
    }
    if (handled) return;
    switch (a.type) {
      case EngageActionType.pushPermission:
        unawaited(
          engage.requestPushPermission().catchError(
            (Object _) => PushState.unknown,
          ),
        );
      case EngageActionType.openScreen:
        final route = a.resolvedRoute;
        if (route != null) legacy?.call(Uri.parse(route));
      case EngageActionType.openUrl || EngageActionType.deepLink:
        final uri = a.uri;
        if (uri != null && uri.hasScheme) legacy?.call(uri);
      default:
        return;
    }
  }
}
