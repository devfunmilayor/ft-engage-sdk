import 'engage_action.dart';

enum InAppButtonStyle { primary, secondary, text }

enum InAppImageAspect { wide, square, tall, fit }

enum InAppAlign { start, center, end, justify }

sealed class InAppBlock {
  const InAppBlock({this.align, this.row});
  final InAppAlign? align;
  final int? row;
}

class HeadingBlock extends InAppBlock {
  const HeadingBlock(this.text, {super.align, super.row});
  final String text;
}

class TextBlock extends InAppBlock {
  const TextBlock(this.text, {super.align, super.row});
  final String text;
}

class Hotspot {
  const Hotspot({
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    required this.actions,
    this.label,
  });
  final double x;
  final double y;
  final double w;
  final double h;
  final List<EngageAction> actions;
  final String? label;
}

class ImageBlock extends InAppBlock {
  const ImageBlock({
    required this.url,
    this.alt = '',
    this.aspect = InAppImageAspect.wide,
    this.hotspots = const [],
    super.align,
    super.row,
  });
  final String url;
  final String alt;
  final InAppImageAspect aspect;
  final List<Hotspot> hotspots;
}

class ButtonBlock extends InAppBlock {
  const ButtonBlock({
    required this.label,
    required this.actions,
    this.style = InAppButtonStyle.primary,
    super.align,
    super.row,
  });
  final String label;
  final InAppButtonStyle style;
  final List<EngageAction> actions;
}

class DividerBlock extends InAppBlock {
  const DividerBlock({super.align, super.row});
}

class SpacerBlock extends InAppBlock {
  const SpacerBlock(this.size, {super.align, super.row});
  final int size;
}

class RatingBlock extends InAppBlock {
  const RatingBlock({
    required this.emoji,
    required this.event,
    this.label,
    super.align,
    super.row,
  });
  final bool emoji;
  final String event;
  final String? label;
}

class CountdownBlock extends InAppBlock {
  const CountdownBlock({
    required this.until,
    this.label,
    super.align,
    super.row,
  });
  final DateTime until;
  final String? label;
}

class CodeBlock extends InAppBlock {
  const CodeBlock({required this.code, this.label, super.align, super.row});
  final String code;
  final String? label;
}

class InAppPage {
  const InAppPage(this.blocks);
  final List<InAppBlock> blocks;
}
