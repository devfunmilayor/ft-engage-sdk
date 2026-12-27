import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoTheme;
import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import '../ft_engage.dart';
import 'app_theme.dart';
import 'design_actions.dart';
import 'design_view.dart';
import 'engage_design.dart';
import 'in_app_card.dart';
import 'in_app_scope.dart';

/// What your app gets for a message with a custom design: draw it yourself,
/// then say what the person did so it is still counted.
class EngageCustomMessage {
  EngageCustomMessage._(this.id, this._tapped, this._dismiss, {this.size});

  /// The size set in the console, for your own drawing to follow.
  final InAppSize? size;

  /// The message's id, as shown in the console.
  final String id;
  final VoidCallback _tapped;
  final VoidCallback _dismiss;

  /// The person acted on it (counts as `inapp.clicked`) and it is finished.
  void tapped() => _tapped();

  /// The person closed it without acting (counts as `inapp.dismissed`).
  void dismiss() => _dismiss();
}

typedef EngageCustomHandler =
    void Function(Map<String, Object?> payload, EngageCustomMessage message);

/// Shows in-app messages over your app.
///
/// Put it in `MaterialApp.builder` so it sits above every screen:
///
/// ```dart
/// MaterialApp(
///   builder: (context, child) => EngageInApp(
///     engage: engage,
///     onAction: (uri) => router.go(uri.path),
///     child: child!,
///   ),
/// )
/// ```
///
/// Messages the console designs (cards, banners, sheets, full screens,
/// carousels, tappable images) are drawn for you. Their buttons run actions:
/// [onEngageAction] is asked first about screens, links, the chat and push
/// permission and returns `true` when it handled the action; closing, paging,
/// copying and tracking are done by the SDK. A message with a custom design
/// goes to [onCustom] so your app draws it.
///
/// Tapping a button reports `inapp.clicked`. Closing it, or tapping outside
/// a card, reports `inapp.dismissed`. [onAction] still works for apps written
/// before 0.27 and receives links and screens as a [Uri].
class EngageInApp extends StatefulWidget {
  const EngageInApp({
    super.key,
    required this.engage,
    required this.child,
    @Deprecated('Use onEngageAction, which also receives screens and the chat.')
    this.onAction,
    this.onEngageAction,
    this.onCustom,
    this.style = const InAppStyle(),
    this.design,
  });

  final FtEngage engage;
  final Widget child;

  /// The older callback: links and screens as a [Uri].
  @Deprecated('Use onEngageAction, which also receives screens and the chat.')
  final void Function(Uri link)? onAction;

  /// Asked first about screens, links, the chat and push permission.
  final EngageActionHandler? onEngageAction;

  /// Draws messages with a custom design.
  final EngageCustomHandler? onCustom;
  final InAppStyle style;

  /// What messages designed to match your app should use where your `Theme`
  /// is not enough.
  final EngageDesign? design;

  @override
  State<EngageInApp> createState() => _EngageInAppState();
}

class _EngageInAppState extends State<EngageInApp> {
  StreamSubscription<InAppMessage>? _sub;
  StreamSubscription<InAppMessage>? _gone;
  InAppMessage? _current;
  bool _selfDrawn = false;
  Timer? _lookTimer;

  @override
  void initState() {
    super.initState();
    _sub = widget.engage.inApp?.due.listen(_show);
    _gone = widget.engage.inApp?.withdrawn.listen((m) {
      if (mounted && _current?.id == m.id) setState(() => _current = null);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Theme.of(context);
    CupertinoTheme.of(context);
    MediaQuery.maybeHighContrastOf(context);
    _reportLookSoon();
  }

  @override
  void didUpdateWidget(EngageInApp old) {
    super.didUpdateWidget(old);
    if (old.design != widget.design || old.style != widget.style) {
      _reportLookSoon();
    }
  }

  /// Waits for the theme to stop changing: it is animated from one to the
  /// next, and the colours in between are not the app's.
  void _reportLookSoon() {
    _lookTimer?.cancel();
    if (!widget.engage.client.config.shareDesign) return;
    _lookTimer = Timer(const Duration(seconds: 2), _reportLook);
  }

  void _reportLook() {
    final platform = widget.engage.platform;
    if (!mounted || platform == null) return;
    try {
      final look = appLookOf(
        context,
        platform: platform,
        design: widget.design,
        style: widget.style,
      );
      if (look != null) unawaited(widget.engage.reportAppLook(look));
    } on Object {
      return;
    }
  }

  void _show(InAppMessage m) {
    if (!mounted) return;
    final custom = m.design?.layout == InAppDesignLayout.custom;
    final payload = m.design?.custom;
    final handler = widget.onCustom;
    if (custom && payload != null && handler != null) {
      setState(() {
        _current = m;
        _selfDrawn = true;
      });
      unawaited(widget.engage.inApp?.shown(m));
      handler(
        payload,
        EngageCustomMessage._(
          m.id,
          () => _finish(m, acted: true),
          () => _finish(m, acted: false),
          size: m.design?.size,
        ),
      );
      return;
    }
    setState(() {
      _current = m;
      _selfDrawn = false;
    });
    unawaited(widget.engage.inApp?.shown(m));
  }

  void _finish(InAppMessage m, {required bool acted}) {
    if (_current?.id != m.id) return;
    if (mounted) setState(() => _current = null);
    final engine = widget.engage.inApp;
    unawaited(acted ? engine?.clicked(m) : engine?.dismissed(m));
  }

  void _close({required bool acted}) {
    final m = _current;
    if (m == null) return;
    _finish(m, acted: acted);
  }

  InAppActionRunner _runner(
    InAppMessage m,
    void Function(int) goTo,
    VoidCallback close,
  ) => InAppActionRunner(
    engage: widget.engage,
    message: m,
    handler: widget.onEngageAction,
    // ignore: deprecated_member_use_from_same_package
    legacy: widget.onAction,
    onClose: close,
    onPage: goTo,
  );

  Future<void> _plainTap(InAppMessage m) async {
    final action = m.plainAction;
    final result = await _runner(m, (_) {}, () {}).run([?action]);
    _finish(m, acted: result.acted || action == null);
  }

  void _rate(InAppMessage m, String event, int value) {
    unawaited(
      widget.engage
          .track(event, props: {'value': value, 'message': m.id})
          .catchError((Object _) {}),
    );
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    unawaited(_gone?.cancel());
    _lookTimer?.cancel();
    final m = _current;
    if (m != null) widget.engage.inApp?.release(m);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InAppScope(
    onEngageAction: widget.onEngageAction,
    // ignore: deprecated_member_use_from_same_package
    legacy: widget.onAction,
    style: widget.style,
    design: widget.design,
    child: _build(context),
  );

  Widget _build(BuildContext context) {
    final m = _current;
    final design = m?.design;
    if (m != null && design != null && !_selfDrawn) {
      return Stack(
        children: [
          widget.child,
          Positioned.fill(
            child: InAppDesignView(
              key: ValueKey(m.id),
              message: m,
              design: design,
              style: widget.style,
              mapped: widget.design,
              actions: (goTo, close) => _runner(m, goTo, close),
              onClose: ({required acted}) => _close(acted: acted),
              onRate: (event, value) => _rate(m, event, value),
            ),
          ),
        ],
      );
    }
    final modal = m?.layout == InAppLayout.modal;
    return Stack(
      children: [
        widget.child,
        if (m != null && !_selfDrawn && modal)
          Positioned.fill(
            child: GestureDetector(
              key: const Key('ft-in-app-barrier'),
              onTap: () => _close(acted: false),
              child: const ColoredBox(color: Color(0x8A000000)),
            ),
          ),
        if (m != null && !_selfDrawn)
          Positioned.fill(
            child: SafeArea(
              child: Align(
                alignment: switch (m.position) {
                  InAppPosition.top => Alignment.topCenter,
                  InAppPosition.center => Alignment.center,
                  InAppPosition.bottom => Alignment.bottomCenter,
                },
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey(m.id),
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      builder: (context, t, child) => Opacity(
                        opacity: t,
                        child: Transform.translate(
                          offset: Offset(
                            0,
                            switch (m.position) {
                                  InAppPosition.top => -24,
                                  InAppPosition.center => 12,
                                  InAppPosition.bottom => 24,
                                } *
                                (1 - t),
                          ),
                          child: child,
                        ),
                      ),
                      child: InAppCard(
                        message: m,
                        style: widget.style,
                        onAction: () => unawaited(_plainTap(m)),
                        onClose: () => _close(acted: false),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
