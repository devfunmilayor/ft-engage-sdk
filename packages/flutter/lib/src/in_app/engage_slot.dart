import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoTheme;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import '../ft_engage.dart';
import 'app_theme.dart';
import 'design_actions.dart';
import 'design_view.dart';
import 'engage_design.dart';
import 'in_app_card.dart' show InAppStyle;
import 'in_app_scope.dart';

/// A place in your own screen that the console fills with a banner or a
/// carousel, the highest priority one first.
///
/// ```dart
/// EngageSlot(engage: engage, id: 'home_top')
/// ```
///
/// Empty takes no space. A message fetched earlier is there on the first
/// frame, also offline. The slot is reported so the console can offer it.
/// Buttons, colours and [EngageDesign] are taken from the `EngageInApp` above
/// unless given here.
class EngageSlot extends StatefulWidget {
  const EngageSlot({
    super.key,
    required this.engage,
    required this.id,
    this.screen,
    this.style,
    this.design,
    this.onEngageAction,
  });

  final FtEngage engage;

  /// Up to 40 lower-case letters, numbers and underscores, starting with a
  /// letter, such as `home_top`.
  final String id;

  /// The screen the slot is on, as you want the console to name it. The
  /// screen being tracked by default.
  final String? screen;
  final InAppStyle? style;
  final EngageDesign? design;

  /// Asked first about screens, links, the chat and push permission.
  final EngageActionHandler? onEngageAction;

  @override
  State<EngageSlot> createState() => _EngageSlotState();
}

class _EngageSlotState extends State<EngageSlot> {
  InAppMessage? _message;
  void Function()? _stop;
  Timer? _watch;
  Timer? _lookTimer;
  bool _tapped = false;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(EngageSlot old) {
    super.didUpdateWidget(old);
    if (old.engage != widget.engage || old.id != widget.id) {
      _stop?.call();
      _attach();
    } else if (old.screen != widget.screen) {
      _reportAfterFrame();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Theme.of(context);
    CupertinoTheme.of(context);
    _reportLookSoon();
  }

  @override
  void dispose() {
    _stop?.call();
    _watch?.cancel();
    _lookTimer?.cancel();
    super.dispose();
  }

  void _attach() {
    final engine = widget.engage.inApp;
    _stop = engine?.onChange(_fill);
    _set(engine?.slotMessage(widget.id));
    unawaited(engine?.refresh().catchError((Object _) {}));
  }

  void _fill() {
    if (!mounted) return;
    setState(() => _set(widget.engage.inApp?.slotMessage(widget.id)));
  }

  void _set(InAppMessage? next) {
    if (next?.id != _message?.id) {
      _tapped = false;
      _watch?.cancel();
      _watch = null;
    }
    _message = next;
    if (next != null) {
      _watch ??= Timer.periodic(
        const Duration(milliseconds: 500),
        (_) => _checkSeen(),
      );
    }
    _reportAfterFrame();
  }

  void _reportAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _report());
  }

  void _report() {
    final platform = widget.engage.platform;
    if (!mounted || platform == null) return;
    final box = context.findRenderObject();
    final size = box is RenderBox && box.hasSize ? box.size : null;
    unawaited(
      widget.engage.client
          .slotSeen(
            id: widget.id,
            platform: platform,
            sdk: 'flutter',
            release: kReleaseMode,
            screen: widget.screen ?? widget.engage.insights?.screen,
            width: size?.width,
            height: size?.height,
          )
          .catchError((Object _) => false),
    );
  }

  /// An app with slots and no pop-ups still says how it looks.
  void _reportLookSoon() {
    _lookTimer?.cancel();
    if (!widget.engage.client.config.shareDesign) return;
    _lookTimer = Timer(const Duration(seconds: 2), () {
      final platform = widget.engage.platform;
      if (!mounted || platform == null) return;
      final scope = InAppScope.of(context);
      try {
        final look = appLookOf(
          context,
          platform: platform,
          design: widget.design ?? scope?.design,
          style: widget.style ?? scope?.style ?? const InAppStyle(),
        );
        if (look != null) unawaited(widget.engage.reportAppLook(look));
      } on Object {
        return;
      }
    });
  }

  /// Counts the view once half of the card is on screen.
  void _checkSeen() {
    final m = _message;
    final app = WidgetsBinding.instance.lifecycleState;
    if (m == null ||
        !mounted ||
        (app != null && app != AppLifecycleState.resumed) ||
        // `valuesOf` is newer than the oldest Flutter this package takes.
        // ignore: deprecated_member_use
        !TickerMode.of(context) ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || box.size.isEmpty) return;
    final card = box.localToGlobal(Offset.zero) & box.size;
    final inside = card.intersect(Offset.zero & MediaQuery.sizeOf(context));
    if (inside.width <= 0 ||
        inside.height <= 0 ||
        inside.width * inside.height < card.width * card.height * 0.5) {
      return;
    }
    _watch?.cancel();
    unawaited(widget.engage.inApp?.slotShown(m));
  }

  void _onTap(InAppMessage m, List<EngageAction> actions) {
    final counts = actions.any(
      (a) =>
          a.type != EngageActionType.close && a.type != EngageActionType.page,
    );
    if (!counts || _tapped) return;
    _tapped = true;
    final label = _label(m, actions);
    unawaited(
      widget.engage.inApp?.slotTapped(
        m,
        button: label == null || label.isEmpty
            ? null
            : label.substring(0, label.length.clamp(0, 60)),
      ),
    );
  }

  static String? _label(InAppMessage m, List<EngageAction> actions) {
    for (final page in m.design!.pages) {
      for (final b in page.blocks) {
        if (b is ButtonBlock && identical(b.actions, actions)) return b.label;
        if (b is ImageBlock) {
          for (final h in b.hotspots) {
            if (identical(h.actions, actions)) return h.label;
          }
        }
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final m = _message;
    final scope = InAppScope.of(context);
    // Zero height at the width given, so the console learns how wide it is.
    if (m == null) {
      return const LimitedBox(
        maxWidth: 0,
        child: SizedBox(width: double.infinity, height: 0),
      );
    }
    final engine = widget.engage.inApp!;
    return LimitedBox(
      maxWidth: 360,
      child: SizedBox(
        width: double.infinity,
        child: InAppDesignView(
          key: ValueKey('${m.id} ${m.updatedAt}'),
          message: m,
          design: m.design!,
          style: widget.style ?? scope?.style ?? const InAppStyle(),
          mapped: widget.design ?? scope?.design,
          inline: true,
          onTap: (actions) => _onTap(m, actions),
          actions: (goTo, close) => InAppActionRunner(
            engage: widget.engage,
            message: m,
            handler: widget.onEngageAction ?? scope?.onEngageAction,
            legacy: scope?.legacy,
            onClose: close,
            onPage: goTo,
          ),
          onClose: ({required acted}) =>
              unawaited(engine.slotClosed(m, tapped: _tapped)),
          onRate: (event, value) => unawaited(
            widget.engage
                .track(event, props: {'value': value, 'message': m.id})
                .catchError((Object _) {}),
          ),
        ),
      ),
    );
  }
}
