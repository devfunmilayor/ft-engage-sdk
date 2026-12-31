import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

String blockType(InAppBlock b) => switch (b) {
  HeadingBlock() => 'heading',
  TextBlock() => 'text',
  ImageBlock() => 'image',
  ButtonBlock() => 'button',
  DividerBlock() => 'divider',
  SpacerBlock() => 'spacer',
  RatingBlock() => 'rating',
  CountdownBlock() => 'countdown',
  CodeBlock() => 'code',
};

/// The space the console asked for above [b], or null for the usual space.
double? gapAbove(BuildContext context, InAppBlock b) =>
    b.box?.boxFor(MediaQuery.sizeOf(context).width).gap?.toDouble();

/// Draws one block at the size chosen for it. A block without one is left
/// exactly as it was.
class ElementFrame extends StatelessWidget {
  const ElementFrame({
    super.key,
    required this.block,
    required this.builder,
    this.banner = false,
  });

  final InAppBlock block;
  final Widget Function(BuildContext context, InAppElementSize? size) builder;
  final bool banner;

  @override
  Widget build(BuildContext context) {
    if (block.box == null) return builder(context, null);
    return LayoutBuilder(
      builder: (context, room) {
        final media = MediaQuery.of(context);
        final size = resolveElementSize(
          block.box,
          type: blockType(block),
          windowWidth: media.size.width,
          room: room.hasBoundedWidth ? room.maxWidth : media.size.width,
          textScale: media.textScaler.scale(14) / 14,
        );
        if (size == null || (size.width == null && size.height == null)) {
          return builder(context, size);
        }
        return Align(
          alignment: switch (block.align) {
            InAppAlign.start ||
            InAppAlign.justify => AlignmentDirectional.centerStart,
            InAppAlign.end => AlignmentDirectional.centerEnd,
            InAppAlign.center => AlignmentDirectional.center,
            null =>
              banner
                  ? AlignmentDirectional.centerStart
                  : AlignmentDirectional.center,
          },
          heightFactor: 1,
          child: _box(context, size),
        );
      },
    );
  }

  Widget _box(BuildContext context, InAppElementSize size) {
    final width = size.width?.toDouble();
    final height = size.height?.toDouble();
    // Without a chosen width a block keeps the width it had before.
    final usual = banner ? null : double.infinity;
    final child = builder(context, size);
    return switch (block) {
      HeadingBlock() || TextBlock() => SizedBox(
        width: width ?? usual,
        height: height,
        child: height == null
            ? child
            : SingleChildScrollView(primary: false, child: child),
      ),
      ButtonBlock() => SizedBox(width: width ?? usual, child: child),
      ImageBlock() ||
      DividerBlock() ||
      SpacerBlock() => SizedBox(width: width ?? double.infinity, child: child),
      RatingBlock() => _words(width, height, 260, child),
      CodeBlock() => _words(width, height, 160, child),
      CountdownBlock() => _words(width, height, 0, child),
    };
  }

  Widget _words(double? width, double? height, double least, Widget child) =>
      ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: width ?? (banner ? 0 : double.infinity),
          maxWidth: width ?? double.infinity,
          minHeight: height ?? 0,
        ),
        child: width != null && width < least
            ? FittedBox(
                fit: BoxFit.scaleDown,
                child: SizedBox(width: least, child: child),
              )
            : child,
      );
}

/// A button's style when a height or width was chosen: it takes exactly that,
/// and grows only when its label needs more. [side] is the usual padding at
/// each end, kept while no width was chosen.
ButtonStyle? boxedButton(
  ButtonStyle? style,
  InAppElementSize? size, {
  required double side,
}) {
  if (size == null || (size.width == null && size.height == null)) return style;
  final least = style?.minimumSize?.resolve(const {});
  return (style ?? const ButtonStyle()).copyWith(
    minimumSize: WidgetStatePropertyAll(
      Size(
        size.width == null ? 64 : 0,
        size.height?.toDouble() ?? least?.height ?? 40,
      ),
    ),
    fixedSize: const WidgetStatePropertyAll(Size.infinite),
    maximumSize: const WidgetStatePropertyAll(Size.infinite),
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(
        horizontal: size.width == null ? side : 8,
        vertical: size.height == null ? 8 : 2,
      ),
    ),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.standard,
  );
}

/// The thickness of a sized divider.
Widget boxedDivider(InAppElementSize size, Color color) => Divider(
  color: color,
  thickness: size.height?.toDouble(),
  height: size.height == null || size.height! < 16
      ? 16
      : size.height!.toDouble(),
);
