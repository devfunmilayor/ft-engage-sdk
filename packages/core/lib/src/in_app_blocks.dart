import 'engage_action.dart';
import 'in_app_element_size.dart';
import 'in_app_font.dart';

export 'in_app_element_size.dart';
export 'in_app_font.dart';

enum InAppButtonStyle { primary, secondary, text }

enum InAppImageAspect { wide, square, tall, fit }

enum InAppAlign { start, center, end, justify }

sealed class InAppBlock {
  const InAppBlock({this.align, this.row, this.box});
  final InAppAlign? align;
  final int? row;
  final InAppBlockBox? box;
}

class HeadingBlock extends InAppBlock {
  const HeadingBlock(this.text, {this.font, super.align, super.row, super.box});
  final InAppFont? font;
  final String text;
}

class TextBlock extends InAppBlock {
  const TextBlock(this.text, {this.font, super.align, super.row, super.box});
  final InAppFont? font;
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
    super.box,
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
    this.font,
    super.align,
    super.row,
    super.box,
  });
  final String label;
  final InAppButtonStyle style;
  final List<EngageAction> actions;
  final InAppFont? font;
}

class DividerBlock extends InAppBlock {
  const DividerBlock({super.align, super.row, super.box});
}

class SpacerBlock extends InAppBlock {
  const SpacerBlock(this.size, {super.align, super.row, super.box});
  final int size;
}

class RatingBlock extends InAppBlock {
  const RatingBlock({
    required this.emoji,
    required this.event,
    this.label,
    this.font,
    super.align,
    super.row,
    super.box,
  });
  final bool emoji;
  final String event;
  final String? label;
  final InAppFont? font;
}

class CountdownBlock extends InAppBlock {
  const CountdownBlock({
    required this.until,
    this.label,
    this.font,
    super.align,
    super.row,
    super.box,
  });
  final DateTime until;
  final String? label;
  final InAppFont? font;
}

class CodeBlock extends InAppBlock {
  const CodeBlock({
    required this.code,
    this.label,
    this.font,
    super.align,
    super.row,
    super.box,
  });
  final String code;
  final String? label;
  final InAppFont? font;
}

class InAppPage {
  const InAppPage(this.blocks);
  final List<InAppBlock> blocks;
}
