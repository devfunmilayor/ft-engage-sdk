import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'element_frame.dart';
import 'sized_frame.dart';

import 'font_style.dart';

/// Colours and sizes every block draws with, from the message's design,
/// falling back to your [InAppStyle] and the app's theme.
class DesignTheme {
  const DesignTheme({
    required this.text,
    required this.muted,
    required this.accent,
    required this.onAccent,
    required this.radius,
    required this.textTheme,
  });

  final Color text;
  final Color muted;
  final Color accent;
  final Color onAccent;
  final double radius;
  final TextTheme textTheme;
}

typedef RunActions = Future<void> Function(List<EngageAction> actions);
typedef OnRate = void Function(String event, int value);

class DesignBlocks extends StatelessWidget {
  const DesignBlocks({
    super.key,
    required this.blocks,
    required this.theme,
    required this.run,
    required this.onRate,
    this.stretch = true,
  });

  final List<InAppBlock> blocks;
  final DesignTheme theme;
  final RunActions run;
  final OnRate onRate;
  final bool stretch;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: stretch
        ? CrossAxisAlignment.stretch
        : CrossAxisAlignment.start,
    children: [
      for (final (i, b) in blocks.indexed) ...[
        if (gapAbove(context, b) case final gap?)
          SizedBox(height: gap)
        else if (i > 0 && b is! SpacerBlock && blocks[i - 1] is! SpacerBlock)
          const SizedBox(height: 10),
        ElementFrame(
          block: b,
          banner: !stretch,
          builder: (context, size) => _block(context, b, i, size),
        ),
      ],
    ],
  );

  Widget _block(
    BuildContext context,
    InAppBlock b,
    int i,
    InAppElementSize? size,
  ) => switch (b) {
    HeadingBlock() => Semantics(
      header: true,
      child: Text(
        b.text,
        key: const Key('ft-in-app-heading'),
        textAlign: TextAlign.center,
        style: withBlockFont(
          theme.textTheme.titleLarge?.copyWith(color: theme.text),
          b.font,
        ),
      ),
    ),
    TextBlock() => Text(
      b.text,
      key: const Key('ft-in-app-text'),
      textAlign: TextAlign.center,
      style: withBlockFont(
        theme.textTheme.bodyMedium?.copyWith(color: theme.muted),
        b.font,
      ),
    ),
    ImageBlock() => DesignImage(
      block: b,
      run: run,
      radius: theme.radius,
      size: size,
    ),
    ButtonBlock() => _button(b, i, size),
    DividerBlock() =>
      size == null
          ? Divider(color: theme.muted.withValues(alpha: 0.3))
          : boxedDivider(size, theme.muted.withValues(alpha: 0.3)),
    SpacerBlock() => SizedBox(
      height: size?.height?.toDouble() ?? b.size.toDouble(),
    ),
    RatingBlock() => DesignRating(block: b, theme: theme, onRate: onRate),
    CountdownBlock() => DesignCountdown(block: b, theme: theme),
    CodeBlock() => DesignCode(block: b, theme: theme),
  };

  Widget _button(ButtonBlock b, int i, InAppElementSize? size) {
    final key = Key('ft-in-app-button-$i');
    void tap() => unawaited(run(b.actions));
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(theme.radius.clamp(8, 28)),
    );
    return switch (b.style) {
      InAppButtonStyle.primary => FilledButton(
        key: key,
        style: boxedButton(
          FilledButton.styleFrom(
            backgroundColor: theme.accent,
            foregroundColor: theme.onAccent,
            shape: shape,
          ),
          size,
          side: 24,
        ),
        onPressed: tap,
        child: Text(b.label, style: withBlockFont(null, b.font)),
      ),
      InAppButtonStyle.secondary => OutlinedButton(
        key: key,
        style: boxedButton(
          OutlinedButton.styleFrom(
            foregroundColor: theme.accent,
            side: BorderSide(color: theme.accent),
            shape: shape,
          ),
          size,
          side: 24,
        ),
        onPressed: tap,
        child: Text(b.label, style: withBlockFont(null, b.font)),
      ),
      InAppButtonStyle.text => TextButton(
        key: key,
        style: boxedButton(
          TextButton.styleFrom(foregroundColor: theme.muted),
          size,
          side: 12,
        ),
        onPressed: tap,
        child: Text(b.label, style: withBlockFont(null, b.font)),
      ),
    };
  }
}

/// A picture with its alternative text, and tappable areas when it has them.
class DesignImage extends StatelessWidget {
  const DesignImage({
    super.key,
    required this.block,
    required this.run,
    required this.radius,
    this.size,
  });

  final ImageBlock block;
  final RunActions run;
  final double radius;
  final InAppElementSize? size;

  @override
  Widget build(BuildContext context) {
    final fit = block.aspect == InAppImageAspect.fit;
    final chosen = PictureSizing.of(context);
    final tall = size?.height?.toDouble();
    Widget image = Image.network(
      block.url,
      height: tall,
      fit: switch (size?.fit ?? chosen?.fit) {
        'contain' => BoxFit.contain,
        'cover' => BoxFit.cover,
        _ => fit ? BoxFit.fitWidth : BoxFit.cover,
      },
      width: double.infinity,
      semanticLabel: block.alt,
      excludeFromSemantics: block.alt.isEmpty,
      frameBuilder: (context, child, frame, sync) => AnimatedOpacity(
        opacity: frame == null && !sync ? 0 : 1,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        child: child,
      ),
      errorBuilder: (_, _, _) => const SizedBox(height: 0),
    );
    if (block.hotspots.isNotEmpty) {
      image = Stack(
        children: [
          image,
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, c) => Stack(
                children: [
                  for (final (i, h) in block.hotspots.indexed)
                    Positioned(
                      left: h.x * c.maxWidth,
                      top: h.y * c.maxHeight,
                      width: h.w * c.maxWidth,
                      height: h.h * c.maxHeight,
                      child: Semantics(
                        button: true,
                        label: h.label ?? block.alt,
                        child: GestureDetector(
                          key: Key('ft-in-app-hotspot-$i'),
                          behavior: HitTestBehavior.translucent,
                          onTap: () => unawaited(run(h.actions)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    }
    final ratio =
        chosen?.aspect ??
        switch (block.aspect) {
          InAppImageAspect.wide => 16 / 9,
          InAppImageAspect.square => 1.0,
          InAppImageAspect.tall => 3 / 4,
          InAppImageAspect.fit => null,
        };
    return ClipRRect(
      key: const Key('ft-in-app-image'),
      borderRadius: BorderRadius.circular(radius.clamp(0, 16)),
      child: tall != null
          ? SizedBox(height: tall, width: double.infinity, child: image)
          : ratio == null
          ? image
          : AspectRatio(aspectRatio: ratio, child: image),
    );
  }
}

class DesignRating extends StatefulWidget {
  const DesignRating({
    super.key,
    required this.block,
    required this.theme,
    required this.onRate,
    this.adaptive = false,
  });

  final RatingBlock block;
  final DesignTheme theme;
  final OnRate onRate;

  /// Wraps onto a second line and keeps each face large enough to tap.
  final bool adaptive;

  @override
  State<DesignRating> createState() => _DesignRatingState();
}

class _DesignRatingState extends State<DesignRating> {
  int _value = 0;
  static const _faces = ['😠', '😕', '😐', '🙂', '😍'];

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    return Column(
      children: [
        if (widget.block.label != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              widget.block.label!,
              style: withBlockFont(
                t.textTheme.bodyMedium?.copyWith(color: t.muted),
                widget.block.font,
              ),
            ),
          ),
        _line(
          children: [
            for (var n = 1; n <= 5; n++)
              Semantics(
                button: true,
                selected: _value == n,
                label: '$n of 5',
                child: InkResponse(
                  key: Key('ft-in-app-rating-$n'),
                  onTap: () {
                    setState(() => _value = n);
                    widget.onRate(widget.block.event, n);
                  },
                  child: Padding(
                    padding: EdgeInsets.all(widget.adaptive ? 7 : 6),
                    child: widget.block.emoji
                        ? Opacity(
                            opacity: _value == 0 || _value == n ? 1 : 0.35,
                            child: Text(
                              _faces[n - 1],
                              style: const TextStyle(fontSize: 30),
                            ),
                          )
                        : Icon(
                            n <= _value
                                ? Icons.star_rounded
                                : Icons.star_outline_rounded,
                            size: 34,
                            color: t.accent,
                          ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _line({required List<Widget> children}) => widget.adaptive
      ? Wrap(alignment: WrapAlignment.center, children: children)
      : Row(mainAxisAlignment: MainAxisAlignment.center, children: children);
}

class DesignCountdown extends StatefulWidget {
  const DesignCountdown({
    super.key,
    required this.block,
    required this.theme,
    this.textAlign = TextAlign.center,
  });

  final CountdownBlock block;
  final DesignTheme theme;
  final TextAlign textAlign;

  @override
  State<DesignCountdown> createState() => _DesignCountdownState();
}

class _DesignCountdownState extends State<DesignCountdown> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  String _left() {
    final d = widget.block.until.difference(DateTime.now());
    if (d.isNegative) return '00:00:00';
    final clock =
        '${_two(d.inHours % 24)}:${_two(d.inMinutes % 60)}:${_two(d.inSeconds % 60)}';
    return d.inDays > 0 ? '${d.inDays}d $clock' : clock;
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final text = [
      if (widget.block.label != null) widget.block.label!,
      _left(),
    ].join(' ');
    return Semantics(
      container: true,
      child: Text(
        text,
        key: const Key('ft-in-app-countdown'),
        textAlign: widget.textAlign,
        style: withBlockFont(
          t.textTheme.titleMedium?.copyWith(
            color: t.accent,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          widget.block.font,
        ),
      ),
    );
  }
}

class DesignCode extends StatefulWidget {
  const DesignCode({
    super.key,
    required this.block,
    required this.theme,
    this.adaptive = false,
  });

  final CodeBlock block;
  final DesignTheme theme;

  /// Lets a long code wrap, with a larger copy button.
  final bool adaptive;

  @override
  State<DesignCode> createState() => _DesignCodeState();
}

class _DesignCodeState extends State<DesignCode> {
  bool _copied = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    return Column(
      children: [
        if (widget.block.label != null)
          Text(
            widget.block.label!,
            style: t.textTheme.bodySmall?.copyWith(color: t.muted),
          ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            border: Border.all(color: t.accent),
            borderRadius: BorderRadius.circular(t.radius.clamp(6, 16)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.adaptive) Flexible(child: _code(t)) else _code(t),
              const SizedBox(width: 8),
              Semantics(
                label: _copied ? 'Copied' : 'Copy code',
                button: true,
                excludeSemantics: true,
                child: SizedBox(
                  width: widget.adaptive ? 48 : 36,
                  height: widget.adaptive ? 48 : 36,
                  child: IconButton(
                    key: const Key('ft-in-app-code-copy'),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      _copied ? Icons.check : Icons.copy_rounded,
                      size: 18,
                      color: t.accent,
                    ),
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: widget.block.code),
                      );
                      if (mounted) setState(() => _copied = true);
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _code(DesignTheme t) => SelectableText(
    widget.block.code,
    key: const Key('ft-in-app-code'),
    style: withBlockFont(
      t.textTheme.titleMedium?.copyWith(
        color: t.text,
        letterSpacing: 1.5,
        fontWeight: FontWeight.w700,
      ),
      widget.block.font,
    ),
  );
}
