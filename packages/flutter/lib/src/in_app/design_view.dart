import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'adaptive_view.dart';
import 'app_theme.dart';
import 'design_actions.dart';
import 'design_blocks.dart';
import 'engage_design.dart';
import 'sized_frame.dart';
import 'in_app_card.dart' show InAppStyle;

/// Draws a version 2 message: its layout, pages, style and animation.
///
/// Reports through [onClose]: `acted` is true when the person did something
/// more than close it.
class InAppDesignView extends StatefulWidget {
  const InAppDesignView({
    super.key,
    required this.message,
    required this.design,
    required this.style,
    required this.actions,
    required this.onClose,
    required this.onRate,
    this.mapped,
    this.inline = false,
    this.onTap,
  });

  final InAppMessage message;
  final InAppDesign design;
  final InAppStyle style;
  final InAppActionRunner Function(void Function(int) goTo, VoidCallback close)
  actions;
  final void Function({required bool acted}) onClose;
  final OnRate onRate;
  final EngageDesign? mapped;

  /// Drawn inside the app's own screen, in a slot, not over it.
  final bool inline;

  /// Told what a button or picture area is about to do.
  final void Function(List<EngageAction> actions)? onTap;

  @override
  State<InAppDesignView> createState() => _InAppDesignViewState();
}

class _InAppDesignViewState extends State<InAppDesignView> {
  int _page = 0;
  bool _forward = true;
  late final InAppActionRunner _runner;
  bool _acted = false;

  InAppDesign get _d => widget.design;
  InAppDesignStyle get _s => _d.style;

  @override
  void initState() {
    super.initState();
    _runner = widget.actions(_goTo, _closeNow);
  }

  void _goTo(int page) {
    final next = page.clamp(0, _d.pages.length - 1);
    if (next == _page) return;
    setState(() {
      _forward = next > _page;
      _page = next;
    });
  }

  void _closeNow() => widget.onClose(acted: _acted);

  Future<void> _run(List<EngageAction> actions) async {
    widget.onTap?.call(actions);
    final result = await _runner.run(actions);
    if (result.acted) _acted = true;
    // A slot's close is kept even when the action has already left the screen.
    if (result.close && (mounted || widget.inline)) {
      widget.onClose(acted: _acted);
    }
  }

  DesignTheme _theme(BuildContext context, Color background) {
    final scheme = Theme.of(context).colorScheme;
    final accent = _s.accent != null
        ? Color(_s.accent!)
        : widget.style.button ?? scheme.primary;
    final text = _s.text != null
        ? Color(_s.text!)
        : widget.style.text ?? scheme.onSurface;
    return DesignTheme(
      text: text,
      muted: _s.text != null
          ? Color(_s.text!).withValues(alpha: 0.75)
          : widget.style.muted ?? scheme.onSurfaceVariant,
      accent: accent,
      onAccent: _s.buttonText != null
          ? Color(_s.buttonText!)
          : widget.style.buttonText ??
                (ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
                    ? Colors.white
                    : Colors.black),
      radius: (_s.radius ?? widget.style.radius.round()).toDouble(),
      textTheme: Theme.of(context).textTheme,
    );
  }

  @override
  Widget build(BuildContext context) {
    final adaptive = adaptiveLook(context, _d, widget.mapped, widget.style);
    if (adaptive != null) {
      final (look, app) = adaptive;
      return AdaptiveDesignView(
        messageId: widget.message.id,
        design: _d,
        look: look,
        app: app,
        page: _page,
        forward: _forward,
        goTo: _goTo,
        run: _run,
        onRate: widget.onRate,
        onClose: () => widget.onClose(acted: _acted),
        inline: widget.inline,
        entrance: (animation, position, child) =>
            _Entrance(animation: animation, position: position, child: child),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final background = _s.background != null
        ? Color(_s.background!)
        : widget.style.background ?? scheme.surfaceContainerHigh;
    final theme = _theme(context, background);
    final layout = _d.layout;
    final banner = layout == InAppDesignLayout.banner;
    final position = _position();
    final inline = widget.inline;
    final reduce = MediaQuery.disableAnimationsOf(context);

    Widget page = KeyedSubtree(
      key: ValueKey(_page),
      child: DesignBlocks(
        blocks: _d.pages[_page].blocks,
        theme: theme,
        run: _run,
        onRate: widget.onRate,
        stretch: !banner,
      ),
    );
    if (_d.pages.length > 1) {
      page = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (v < -200) _goTo(_page + 1);
          if (v > 200) _goTo(_page - 1);
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSwitcher(
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              transitionBuilder: (child, anim) => SlideTransition(
                position: Tween(
                  begin: Offset(_forward ? 0.25 : -0.25, 0),
                  end: Offset.zero,
                ).animate(anim),
                child: FadeTransition(opacity: anim, child: child),
              ),
              child: page,
            ),
            const SizedBox(height: 10),
            Row(
              key: const Key('ft-in-app-dots'),
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _d.pages.length; i++)
                  Semantics(
                    label: 'Page ${i + 1} of ${_d.pages.length}',
                    selected: i == _page,
                    child: Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == _page
                            ? theme.accent
                            : theme.muted.withValues(alpha: 0.35),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    final close = _s.closeButton
        ? Align(
            alignment: Alignment.topRight,
            child: Semantics(
              button: true,
              label:
                  (Localizations.of<MaterialLocalizations>(
                            context,
                            MaterialLocalizations,
                          ) ??
                          const DefaultMaterialLocalizations())
                      .closeButtonLabel,
              child: IconButton(
                key: const Key('ft-in-app-close'),
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close, size: 18, color: theme.muted),
                onPressed: () => widget.onClose(acted: _acted),
              ),
            ),
          )
        : const SizedBox(height: 8);

    Widget framed(InAppFrameSize? sized) => _card(
      context,
      theme,
      background,
      close,
      page,
      position,
      sized,
    );
    if (!inline) return framed(frameSizeOf(context, _d));
    if (_d.size == null) return framed(null);
    return LayoutBuilder(
      builder: (context, room) {
        final sized = frameSizeOf(context, _d, slotWidth: room.maxWidth);
        return sized == null
            ? framed(null)
            : Center(
                heightFactor: 1,
                child: SizedMessage(size: sized, child: framed(sized)),
              );
      },
    );
  }

  Widget _card(
    BuildContext context,
    DesignTheme theme,
    Color background,
    Widget close,
    Widget page,
    InAppPosition own,
    InAppFrameSize? sized,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final layout = _d.layout;
    final fullscreen = layout == InAppDesignLayout.fullscreen;
    final sheet = layout == InAppDesignLayout.sheet;
    final banner = layout == InAppDesignLayout.banner;
    final dim = !banner;
    final inline = widget.inline;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final position =
        InAppPosition.values
            .where((x) => x.name == sized?.position)
            .firstOrNull ??
        own;
    final padding = sized?.padding?.toDouble();

    final radius = sized?.radius?.toDouble() ?? theme.radius;
    final corners = fullscreen
        ? BorderRadius.zero
        : sheet
        ? BorderRadius.vertical(top: Radius.circular(radius))
        : BorderRadius.circular(
            banner && sized?.radius == null ? radius.clamp(8, 20) : radius,
          );
    final inner = sized == null
        ? SingleChildScrollView(
            primary: inline ? false : null,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [close, page],
            ),
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              close,
              Flexible(child: SingleChildScrollView(primary: false, child: page)),
            ],
          );
    final card = Material(
      key: Key('ft-in-app-${widget.message.id}'),
      color: background,
      elevation: inline
          ? 0
          : banner
          ? 8
          : 12,
      borderRadius: inline ? null : corners,
      shape: inline
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radius.clamp(0, 20)),
              side: BorderSide(color: scheme.outlineVariant),
            )
          : null,
      clipBehavior: inline ? Clip.antiAlias : Clip.none,
      child: PictureSizing(
        size: sized,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            padding ?? (banner ? 12 : 20),
            4,
            padding ?? (banner ? 12 : 20),
            padding ?? (banner ? 12 : 20),
          ),
          child: fullscreen && sized != null
              ? SafeArea(
                  child: Center(
                    child: SizedMessage(size: sized, child: inner),
                  ),
                )
              : inner,
        ),
      ),
    );

    if (inline) return card;

    Widget body;
    if (fullscreen) {
      body = SafeArea(top: false, bottom: false, child: card);
    } else {
      body = SafeArea(
        child: Align(
          alignment: sheet
              ? Alignment.bottomCenter
              : switch (position) {
                  InAppPosition.top => Alignment.topCenter,
                  InAppPosition.center => Alignment.center,
                  InAppPosition.bottom => Alignment.bottomCenter,
                },
          child: Padding(
            padding: sheet
                ? EdgeInsets.zero
                : EdgeInsets.all(sized?.margin.toDouble() ?? 16),
            child: sized == null
                ? ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: sheet ? 560 : 420,
                      maxHeight: MediaQuery.sizeOf(context).height * 0.9,
                    ),
                    child: card,
                  )
                : SizedMessage(
                    size: sized,
                    child: sized.width != null
                        ? card
                        : ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: sheet ? 560 : 420,
                            ),
                            child: card,
                          ),
                  ),
          ),
        ),
      );
    }

    return Stack(
      children: [
        if (dim && !fullscreen)
          Positioned.fill(
            child: GestureDetector(
              key: const Key('ft-in-app-barrier'),
              onTap: _s.dismissOnTapOutside
                  ? () => widget.onClose(acted: _acted)
                  : null,
              child: ColoredBox(
                color: Colors.black.withValues(alpha: _s.overlay ?? 0.54),
              ),
            ),
          ),
        Positioned.fill(
          child: _Entrance(
            animation: reduce ? InAppAnimation.none : _s.animation,
            position: sheet || fullscreen ? InAppPosition.bottom : position,
            child: body,
          ),
        ),
      ],
    );
  }

  InAppPosition _position() {
    final p = InAppPosition.values
        .where((x) => x.name == _d.position)
        .firstOrNull;
    if (p != null) return p;
    return _d.layout == InAppDesignLayout.banner
        ? InAppPosition.top
        : InAppPosition.center;
  }
}

class _Entrance extends StatelessWidget {
  const _Entrance({
    required this.animation,
    required this.position,
    required this.child,
  });

  final InAppAnimation animation;
  final InAppPosition position;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (animation == InAppAnimation.none) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 240),
      curve: animation == InAppAnimation.pop
          ? Curves.easeOutBack
          : Curves.easeOutCubic,
      builder: (context, t, child) {
        final o = t.clamp(0.0, 1.0);
        return switch (animation) {
          InAppAnimation.fade => Opacity(opacity: o, child: child),
          InAppAnimation.slide => Opacity(
            opacity: o,
            child: Transform.translate(
              offset: Offset(
                0,
                (position == InAppPosition.top ? -40 : 40) * (1 - t),
              ),
              child: child,
            ),
          ),
          _ => Opacity(
            opacity: o,
            child: Transform.scale(scale: 0.92 + 0.08 * t, child: child),
          ),
        };
      },
      child: child,
    );
  }
}
