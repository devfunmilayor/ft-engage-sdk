import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'app_theme.dart';
import 'design_blocks.dart';
import 'element_frame.dart';
import 'font_style.dart';
import 'sized_frame.dart';

/// Draws a message designed to match the app, from its resolved [look].
/// Messages saved without `adapt` never come here.
class AdaptiveDesignView extends StatelessWidget {
  const AdaptiveDesignView({
    super.key,
    required this.messageId,
    required this.design,
    required this.look,
    required this.app,
    required this.page,
    required this.forward,
    required this.goTo,
    required this.run,
    required this.onRate,
    required this.onClose,
    required this.entrance,
    this.inline = false,
  });

  final String messageId;
  final InAppDesign design;
  final EngageLook look;
  final AppTheme app;
  final int page;
  final bool forward;
  final void Function(int page) goTo;
  final RunActions run;
  final OnRate onRate;
  final VoidCallback onClose;
  final Widget Function(InAppAnimation, InAppPosition, Widget) entrance;

  /// Drawn inside the app's own screen, in a slot, not over it.
  final bool inline;

  /// A slot grows to fit, so its text is never cut.
  int? get _maxLines => inline ? null : look.frame.maxLines;

  bool get _banner => design.layout == InAppDesignLayout.banner;
  double get _gap => look.space * 1.25;

  DesignTheme _theme(BuildContext context) {
    final base = Theme.of(context).textTheme;
    final factor = look.baseSize / (app.shape.baseSize ?? 14);
    final body = look.font == app.shape.font ? null : look.font;
    final ownHeading = app.shape.headingFont ?? app.shape.font;
    final heading = look.headingFont == ownHeading ? null : look.headingFont;
    TextStyle style(TextStyle? s, double size, String? family) =>
        (s ?? const TextStyle()).copyWith(
          fontFamily: family,
          fontSize: (s?.fontSize ?? size) * factor,
        );
    final c = look.colors;
    return DesignTheme(
      text: Color(c.onSurface),
      muted: Color(c.muted),
      accent: Color(c.accentText),
      onAccent: Color(c.onPrimary),
      radius: look.cardRadius.toDouble(),
      textTheme: TextTheme(
        titleLarge: style(base.titleLarge, 22, heading),
        titleMedium: style(base.titleMedium, 16, heading),
        bodyMedium: style(base.bodyMedium, 14, body),
        bodySmall: style(base.bodySmall, 12, body),
        labelLarge: style(base.labelLarge, 14, body),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 2,
    child: Builder(builder: _build),
  );

  Widget _build(BuildContext context) {
    final theme = _theme(context);
    final frame = look.frame;
    final presentation = frame.presentation;
    final full = presentation == EngagePresentation.full;
    final sheet = presentation == EngagePresentation.sheet;
    final banner = presentation == EngagePresentation.banner;
    final radius = Radius.circular(
      banner ? look.cardRadius.clamp(0, 20).toDouble() : theme.radius,
    );
    final sized = inline ? null : frameSizeOf(context, design);
    final side =
        sized?.padding?.toDouble() ?? look.space * (_banner ? 1.5 : 2.5);
    final corner = sized?.radius == null
        ? radius
        : Radius.circular(sized!.radius!.toDouble());

    if (inline) return _slot(context, theme);

    Widget content = Padding(
      padding: EdgeInsets.fromLTRB(side, 4, side, side),
      child: Column(
        mainAxisSize: full ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (design.style.closeButton)
            _close(context, theme)
          else
            const SizedBox(height: 8),
          Flexible(child: SingleChildScrollView(child: _pages(context, theme))),
        ],
      ),
    );
    if (full && sized != null) {
      content = Center(
        child: SizedMessage(size: sized, child: content),
      );
    }
    content = PictureSizing(size: sized, child: content);
    if (full) content = SafeArea(child: content);
    if (sheet) {
      content = SafeArea(top: false, left: false, right: false, child: content);
    }

    final card = Material(
      key: Key('ft-in-app-$messageId'),
      color: Color(look.colors.surface),
      elevation: banner ? 8 : 12,
      borderRadius: full
          ? BorderRadius.zero
          : sheet
          ? BorderRadius.vertical(top: corner)
          : BorderRadius.all(corner),
      child: content,
    );

    Widget body = full
        ? card
        : SafeArea(
            bottom: !sheet,
            child: LayoutBuilder(
              builder: (context, box) {
                final margin = sheet ? 0.0 : sized?.margin.toDouble() ?? 16.0;
                final room = max(0.0, box.maxHeight - margin * 2);
                final height = MediaQuery.sizeOf(context).height;
                return Align(
                  alignment: _alignment(_placeOf(sized)),
                  child: Padding(
                    padding: EdgeInsets.all(margin),
                    child: sized != null
                        ? SizedMessage(
                            size: sized,
                            child: sized.width != null
                                ? card
                                : SizedBox(
                                    width: frame.width.toDouble(),
                                    child: card,
                                  ),
                          )
                        : ConstrainedBox(
                            constraints: BoxConstraints(
                              maxHeight: frame.short
                                  ? room
                                  : min(room, height * 0.9),
                            ),
                            child: SizedBox(
                              width: frame.width.toDouble(),
                              child: card,
                            ),
                          ),
                  ),
                );
              },
            ),
          );
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    body = DisplayFeatureSubScreen(
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: MediaQuery.removeViewInsets(
          context: context,
          removeBottom: true,
          child: body,
        ),
      ),
    );

    return Stack(
      children: [
        if (!full && !banner)
          Positioned.fill(
            child: GestureDetector(
              key: const Key('ft-in-app-barrier'),
              onTap: design.style.dismissOnTapOutside ? onClose : null,
              child: ColoredBox(
                color: Colors.black.withValues(
                  alpha: design.style.overlay ?? 0.54,
                ),
              ),
            ),
          ),
        Positioned.fill(
          child: entrance(
            InAppAnimation.values.byName(look.motion),
            switch (_placeOf(sized)) {
              _ when sheet || full => InAppPosition.bottom,
              EngagePlace.top || EngagePlace.topEnd => InAppPosition.top,
              EngagePlace.center => InAppPosition.center,
              EngagePlace.bottom ||
              EngagePlace.bottomEnd => InAppPosition.bottom,
            },
            body,
          ),
        ),
      ],
    );
  }

  Widget _slot(BuildContext context, DesignTheme theme) => LayoutBuilder(
    builder: (context, room) {
      final sized = frameSizeOf(context, design, slotWidth: room.maxWidth);
      final side =
          sized?.padding?.toDouble() ?? look.space * (_banner ? 1.5 : 2.5);
      final card = Material(
        key: Key('ft-in-app-$messageId'),
        color: Color(look.colors.surface),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            sized?.radius?.toDouble() ??
                look.cardRadius.clamp(0, 20).toDouble(),
          ),
          side: BorderSide(color: Color(look.colors.outline)),
        ),
        clipBehavior: Clip.antiAlias,
        child: PictureSizing(
          size: sized,
          child: SingleChildScrollView(
            primary: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(side, 4, side, side),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (design.style.closeButton)
                    _close(context, theme)
                  else
                    const SizedBox(height: 8),
                  _pages(context, theme),
                ],
              ),
            ),
          ),
        ),
      );
      return sized == null
          ? card
          : Center(
              heightFactor: 1,
              child: SizedMessage(size: sized, child: card),
            );
    },
  );

  EngagePlace _placeOf(InAppFrameSize? sized) => switch (sized?.position) {
    'top' => EngagePlace.top,
    'center' => EngagePlace.center,
    'bottom' => EngagePlace.bottom,
    _ => look.frame.place,
  };

  static AlignmentGeometry _alignment(EngagePlace place) => switch (place) {
    EngagePlace.top => Alignment.topCenter,
    EngagePlace.center => Alignment.center,
    EngagePlace.bottom => Alignment.bottomCenter,
    EngagePlace.topEnd => AlignmentDirectional.topEnd,
    EngagePlace.bottomEnd => AlignmentDirectional.bottomEnd,
  };

  Widget _close(BuildContext context, DesignTheme theme) {
    final words =
        Localizations.of<MaterialLocalizations>(
          context,
          MaterialLocalizations,
        ) ??
        const DefaultMaterialLocalizations();
    return Align(
      alignment: AlignmentDirectional.topEnd,
      child: Semantics(
        button: true,
        label: words.closeButtonLabel,
        child: IconButton(
          key: const Key('ft-in-app-close'),
          visualDensity: VisualDensity.standard,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: Icon(Icons.close, size: 18, color: theme.muted),
          onPressed: onClose,
        ),
      ),
    );
  }

  Widget _pages(BuildContext context, DesignTheme theme) {
    Widget view = KeyedSubtree(
      key: ValueKey(page),
      child: _page(context, theme),
    );
    final count = design.pages.length;
    if (count == 1) return view;
    final mirror = look.rtl ? -1 : 1;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: (d) {
        final v = (d.primaryVelocity ?? 0) * mirror;
        if (v < -200) goTo(page + 1);
        if (v > 200) goTo(page - 1);
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedSwitcher(
            duration: look.motion == InAppAnimation.none.name
                ? Duration.zero
                : const Duration(milliseconds: 220),
            transitionBuilder: (child, anim) => SlideTransition(
              position: Tween(
                begin: Offset((forward ? 0.25 : -0.25) * mirror, 0),
                end: Offset.zero,
              ).animate(anim),
              child: FadeTransition(opacity: anim, child: child),
            ),
            child: view,
          ),
          const SizedBox(height: 10),
          Row(
            key: const Key('ft-in-app-dots'),
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < count; i++)
                Semantics(
                  label: 'Page ${i + 1} of $count',
                  selected: i == page,
                  child: Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i == page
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

  Widget _page(BuildContext context, DesignTheme theme) {
    final blocks = design.pages[page].blocks;
    var rows = look.pages[page].rows;
    final picture = look.frame.imageBeside && !inline
        ? blocks.indexWhere((b) => b is ImageBlock)
        : -1;
    if (picture >= 0) {
      rows = [
        for (final r in rows)
          if (r.blocks.any((i) => i != picture))
            EngageRow([
              for (final i in r.blocks)
                if (i != picture) i,
            ], stacked: r.stacked),
      ];
    }
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (n, r) in rows.indexed) ...[
          if (gapAbove(context, blocks[r.blocks.first]) case final gap?)
            SizedBox(height: gap)
          else if (n > 0 &&
              blocks[r.blocks.first] is! SpacerBlock &&
              blocks[rows[n - 1].blocks.last] is! SpacerBlock)
            SizedBox(height: _gap),
          _row(context, theme, blocks, r),
        ],
      ],
    );
    if (picture < 0) return column;
    final image = _block(context, theme, blocks[picture], picture);
    if (rows.isEmpty) return image;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: image),
        SizedBox(width: _gap),
        Expanded(child: column),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    DesignTheme theme,
    List<InAppBlock> blocks,
    EngageRow row,
  ) {
    if (row.blocks.length == 1) {
      final i = row.blocks.single;
      return _block(context, theme, blocks[i], i);
    }
    return LayoutBuilder(
      builder: (context, box) {
        final count = row.blocks.length;
        final each = (box.maxWidth - _gap * (count - 1)) / count;
        final stacked =
            row.stacked ||
            row.blocks.any((i) {
              final b = blocks[i];
              return b is ButtonBlock &&
                  _width(
                        context,
                        b.label,
                        withBlockFont(theme.textTheme.labelLarge, b.font),
                      ) >
                      each - 32;
            });
        final children = [
          for (final i in row.blocks) _block(context, theme, blocks[i], i),
        ];
        return stacked
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (n, child) in children.indexed) ...[
                    if (n > 0) SizedBox(height: _gap),
                    child,
                  ],
                ],
              )
            : Row(
                children: [
                  for (final (n, child) in children.indexed) ...[
                    if (n > 0) SizedBox(width: _gap),
                    Expanded(child: child),
                  ],
                ],
              );
      },
    );
  }

  static double _width(BuildContext context, String text, TextStyle? style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  Widget _block(BuildContext context, DesignTheme theme, InAppBlock b, int i) =>
      ElementFrame(
        block: b,
        banner: _banner,
        builder: (context, size) => _part(context, theme, b, i, size),
      );

  Widget _part(
    BuildContext context,
    DesignTheme theme,
    InAppBlock b,
    int i,
    InAppElementSize? size,
  ) {
    final text = switch (b.align) {
      InAppAlign.start => TextAlign.start,
      InAppAlign.center => TextAlign.center,
      InAppAlign.end => TextAlign.end,
      InAppAlign.justify => TextAlign.justify,
      null => _banner ? TextAlign.start : TextAlign.center,
    };
    Widget placed(Widget child) => Align(
      alignment: switch (text) {
        TextAlign.start => AlignmentDirectional.centerStart,
        TextAlign.end => AlignmentDirectional.centerEnd,
        _ => AlignmentDirectional.center,
      },
      child: child,
    );
    return switch (b) {
      HeadingBlock() => Semantics(
        header: true,
        child: _Lines(
          b.text,
          textKey: const Key('ft-in-app-heading'),
          align: text,
          maxLines: size?.height == null ? _maxLines : null,
          style: withBlockFont(
            theme.textTheme.titleLarge!.copyWith(color: theme.text),
            b.font,
          )!,
          accent: theme.accent,
        ),
      ),
      TextBlock() => _Lines(
        b.text,
        textKey: const Key('ft-in-app-text'),
        align: text,
        maxLines: size?.height == null ? _maxLines : null,
        style: withBlockFont(
          theme.textTheme.bodyMedium!.copyWith(color: theme.muted),
          b.font,
        )!,
        accent: theme.accent,
      ),
      ImageBlock() => DesignImage(
        block: b,
        run: run,
        radius: theme.radius,
        size: size,
      ),
      ButtonBlock() =>
        size?.width != null || (b.align == null && !_banner)
            ? _button(theme, b, i, size)
            : placed(_button(theme, b, i, size)),
      DividerBlock() =>
        size == null
            ? Divider(color: Color(look.colors.outline))
            : boxedDivider(size, Color(look.colors.outline)),
      SpacerBlock() => SizedBox(
        height: size?.height?.toDouble() ?? b.size.toDouble(),
      ),
      RatingBlock() => placed(
        DesignRating(block: b, theme: theme, onRate: onRate, adaptive: true),
      ),
      CountdownBlock() => DesignCountdown(
        block: b,
        theme: theme,
        textAlign: text,
      ),
      CodeBlock() => placed(DesignCode(block: b, theme: theme, adaptive: true)),
    };
  }

  Widget _button(
    DesignTheme theme,
    ButtonBlock b,
    int i,
    InAppElementSize? size,
  ) {
    final key = Key('ft-in-app-button-$i');
    void tap() => run(b.actions);
    final colors = look.colors;
    final least = defaultTargetPlatform == TargetPlatform.android ? 48.0 : 44.0;
    final usual = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(
        Size(48, max(least, look.buttonHeight.toDouble())),
      ),
      fixedSize: const WidgetStatePropertyAll(Size.infinite),
      maximumSize: const WidgetStatePropertyAll(Size.infinite),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      ),
      textStyle: WidgetStatePropertyAll(
        withBlockFont(theme.textTheme.labelLarge, b.font),
      ),
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.padded,
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(look.buttonRadius.toDouble()),
        ),
      ),
    );
    final style = boxedButton(usual, size, side: 16)!;
    final label = Text(b.label, textAlign: TextAlign.center);
    return switch (b.style) {
      InAppButtonStyle.primary => FilledButton(
        key: key,
        style: style.copyWith(
          backgroundColor: WidgetStatePropertyAll(Color(colors.primary)),
          foregroundColor: WidgetStatePropertyAll(Color(colors.onPrimary)),
          side: WidgetStatePropertyAll(
            look.primaryOutline
                ? BorderSide(color: Color(colors.onSurface))
                : BorderSide.none,
          ),
        ),
        onPressed: tap,
        child: label,
      ),
      InAppButtonStyle.secondary => OutlinedButton(
        key: key,
        style: style.copyWith(
          foregroundColor: WidgetStatePropertyAll(theme.accent),
          side: WidgetStatePropertyAll(BorderSide(color: theme.accent)),
        ),
        onPressed: tap,
        child: label,
      ),
      InAppButtonStyle.text => TextButton(
        key: key,
        style: style.copyWith(
          foregroundColor: WidgetStatePropertyAll(theme.accent),
        ),
        onPressed: tap,
        child: label,
      ),
    };
  }
}

/// Text that is cut to [maxLines] with a "More" button when it does not fit,
/// as a banner on a short screen is.
class _Lines extends StatefulWidget {
  const _Lines(
    this.text, {
    required this.textKey,
    required this.style,
    required this.align,
    required this.accent,
    required this.maxLines,
  });

  final String text;
  final Key textKey;
  final TextStyle style;
  final TextAlign align;
  final Color accent;
  final int? maxLines;

  @override
  State<_Lines> createState() => _LinesState();
}

class _LinesState extends State<_Lines> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final lines = _all ? null : widget.maxLines;
    final text = Text(
      widget.text,
      key: widget.textKey,
      textAlign: widget.align,
      style: widget.style,
      maxLines: lines,
      overflow: lines == null ? null : TextOverflow.ellipsis,
    );
    if (lines == null) return text;
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: widget.style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: lines,
        )..layout(maxWidth: box.maxWidth);
        final cut = painter.didExceedMaxLines;
        painter.dispose();
        if (!cut) return text;
        final words =
            Localizations.of<MaterialLocalizations>(
              context,
              MaterialLocalizations,
            ) ??
            const DefaultMaterialLocalizations();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            text,
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const Key('ft-in-app-more'),
                style: TextButton.styleFrom(
                  foregroundColor: widget.accent,
                  minimumSize: const Size(48, 48),
                ),
                onPressed: () => setState(() => _all = true),
                child: Text(words.moreButtonTooltip),
              ),
            ),
          ],
        );
      },
    );
  }
}
