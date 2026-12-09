import 'engage_action.dart';

/// How a version 2 message is laid out on the screen.
enum InAppDesignLayout {
  modal,
  banner,
  sheet,
  fullscreen,
  carousel,
  image,
  custom,
}

enum InAppButtonStyle { primary, secondary, text }

enum InAppImageAspect { wide, square, tall, fit }

enum InAppAnimation { fade, slide, pop, none }

/// A piece of a page. Drawn top to bottom in the order the console set.
sealed class InAppBlock {
  const InAppBlock();
}

class HeadingBlock extends InAppBlock {
  const HeadingBlock(this.text);
  final String text;
}

class TextBlock extends InAppBlock {
  const TextBlock(this.text);
  final String text;
}

/// A tappable area on an image, as fractions (0 to 1) of its width and height.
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
  });
  final String label;
  final InAppButtonStyle style;
  final List<EngageAction> actions;
}

class DividerBlock extends InAppBlock {
  const DividerBlock();
}

class SpacerBlock extends InAppBlock {
  const SpacerBlock(this.size);
  final int size;
}

/// Stars or faces; tapping one sends [event] with the value (1 to 5).
class RatingBlock extends InAppBlock {
  const RatingBlock({required this.emoji, required this.event, this.label});
  final bool emoji;
  final String event;
  final String? label;
}

class CountdownBlock extends InAppBlock {
  const CountdownBlock({required this.until, this.label});
  final DateTime until;
  final String? label;
}

/// A promo code with a copy button.
class CodeBlock extends InAppBlock {
  const CodeBlock({required this.code, this.label});
  final String code;
  final String? label;
}

class InAppPage {
  const InAppPage(this.blocks);
  final List<InAppBlock> blocks;
}

/// The look set in the console for one message. Colours are `0xFFRRGGBB`.
class InAppDesignStyle {
  const InAppDesignStyle({
    this.background,
    this.text,
    this.accent,
    this.buttonText,
    this.radius,
    this.overlay,
    this.dismissOnTapOutside = true,
    this.closeButton = true,
    this.animation = InAppAnimation.pop,
  });
  final int? background;
  final int? text;
  final int? accent;
  final int? buttonText;
  final int? radius;
  final double? overlay;
  final bool dismissOnTapOutside;
  final bool closeButton;
  final InAppAnimation animation;
}

/// A version 2 message design (see `in_app_design.schema.json`). Anything
/// this version does not understand is skipped, so a newer console never
/// breaks an older app.
class InAppDesign {
  const InAppDesign({
    required this.layout,
    required this.pages,
    this.position,
    this.custom,
    this.style = const InAppDesignStyle(),
  });

  final InAppDesignLayout layout;
  final String? position;
  final List<InAppPage> pages;

  /// For [InAppDesignLayout.custom]: the payload your app draws itself.
  final Map<String, Object?>? custom;
  final InAppDesignStyle style;

  static int? _colour(Object? raw) {
    if (raw is! String || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(raw)) {
      return null;
    }
    return 0xFF000000 | int.parse(raw.substring(1), radix: 16);
  }

  static List<EngageAction> _actions(Object? raw) => [
    if (raw is List)
      for (final a in raw.take(3)) ?EngageAction.tryParse(a),
  ];

  static InAppBlock? _block(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    String? text(String k, int max) {
      final v = raw[k];
      return v is String && v.isNotEmpty && v.length <= max ? v : null;
    }

    switch (raw['type']) {
      case 'heading':
        final t = text('text', 120);
        return t == null ? null : HeadingBlock(t);
      case 'text':
        final t = text('text', 600);
        return t == null ? null : TextBlock(t);
      case 'image':
        final url = raw['url'];
        final uri = url is String ? Uri.tryParse(url) : null;
        if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
          return null;
        }
        return ImageBlock(
          url: url as String,
          alt: text('alt', 300) ?? '',
          aspect:
              InAppImageAspect.values
                  .where((a) => a.name == raw['aspect'])
                  .firstOrNull ??
              InAppImageAspect.wide,
          hotspots: [
            if (raw['hotspots'] is List)
              for (final h in (raw['hotspots'] as List).take(4)) ?_hotspot(h),
          ],
        );
      case 'button':
        final label = text('label', 30);
        final actions = _actions(raw['actions']);
        if (label == null || actions.isEmpty) return null;
        return ButtonBlock(
          label: label,
          actions: actions,
          style:
              InAppButtonStyle.values
                  .where((s) => s.name == raw['style'])
                  .firstOrNull ??
              InAppButtonStyle.primary,
        );
      case 'divider':
        return const DividerBlock();
      case 'spacer':
        final size = raw['size'];
        return SpacerBlock(size is int ? size.clamp(4, 48) : 16);
      case 'rating':
        return RatingBlock(
          emoji: raw['kind'] == 'emoji',
          event: text('event', 64) ?? 'inapp.rated',
          label: text('label', 80),
        );
      case 'countdown':
        final until = DateTime.tryParse(raw['until'] as String? ?? '');
        return until == null
            ? null
            : CountdownBlock(until: until, label: text('label', 80));
      case 'code':
        final code = text('code', 40);
        return code == null
            ? null
            : CodeBlock(code: code, label: text('label', 80));
    }
    return null;
  }

  static Hotspot? _hotspot(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    double? f(String k) {
      final v = raw[k];
      return v is num && v >= 0 && v <= 1 ? v.toDouble() : null;
    }

    final x = f('x'), y = f('y'), w = f('w'), h = f('h');
    final actions = _actions(raw['actions']);
    if (x == null || y == null || w == null || h == null || actions.isEmpty) {
      return null;
    }
    return Hotspot(
      x: x,
      y: y,
      w: w,
      h: h,
      actions: actions,
      label: raw['label'] is String ? raw['label'] as String : null,
    );
  }

  static InAppDesign? tryParse(Object? raw) {
    try {
      if (raw is! Map<String, dynamic>) return null;
      final layout = InAppDesignLayout.values
          .where((l) => l.name == raw['layout'])
          .firstOrNull;
      if (layout == null) return null;
      final pages = [
        for (final p in (raw['pages'] as List).take(5))
          InAppPage([
            for (final b
                in ((p as Map<String, dynamic>)['blocks'] as List).take(12))
              ?_block(b),
          ]),
      ].where((p) => p.blocks.isNotEmpty).toList();
      if (pages.isEmpty) return null;
      final s = raw['style'] is Map<String, dynamic>
          ? raw['style'] as Map<String, dynamic>
          : const <String, dynamic>{};
      return InAppDesign(
        layout: layout,
        position: raw['position'] as String?,
        pages: pages,
        custom: raw['custom'] is Map<String, dynamic>
            ? raw['custom'] as Map<String, Object?>
            : null,
        style: InAppDesignStyle(
          background: _colour(s['background']),
          text: _colour(s['text']),
          accent: _colour(s['accent']),
          buttonText: _colour(s['buttonText']),
          radius: s['radius'] is int ? (s['radius'] as int).clamp(0, 32) : null,
          overlay: s['overlay'] is num
              ? (s['overlay'] as num).toDouble().clamp(0.0, 0.9)
              : null,
          dismissOnTapOutside: s['dismissOnTapOutside'] != false,
          closeButton: s['closeButton'] != false,
          animation:
              InAppAnimation.values
                  .where((a) => a.name == s['animation'])
                  .firstOrNull ??
              InAppAnimation.pop,
        ),
      );
    } on Object {
      return null;
    }
  }
}
