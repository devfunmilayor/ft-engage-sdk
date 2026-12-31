import 'engage_action.dart';
import 'in_app_blocks.dart';

List<EngageAction> _actions(Object? raw) => [
  if (raw is List)
    for (final a in raw.take(3)) ?EngageAction.tryParse(a),
];

InAppAlign? _align(Object? raw, Object? type) {
  final found = InAppAlign.values.where((a) => a.name == raw).firstOrNull;
  return found == InAppAlign.justify && type != 'text' ? null : found;
}

InAppBlock? parseInAppBlock(Object? raw) {
  if (raw is! Map<String, dynamic>) return null;
  String? text(String k, int max) {
    final v = raw[k];
    return v is String && v.isNotEmpty && v.length <= max ? v : null;
  }

  final align = _align(raw['align'], raw['type']);
  final font = InAppFont.parse(raw['font']);
  final r = raw['row'];
  final row = r is int && r >= 1 && r <= 12 ? r : null;

  final box = InAppBlockBox.tryParse(raw['box']);

  switch (raw['type']) {
    case 'heading':
      final t = text('text', 120);
      return t == null
          ? null
          : HeadingBlock(t, font: font, align: align, row: row, box: box);
    case 'text':
      final t = text('text', 600);
      return t == null
          ? null
          : TextBlock(t, font: font, align: align, row: row, box: box);
    case 'image':
      final url = raw['url'];
      final uri = url is String ? Uri.tryParse(url) : null;
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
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
        align: align,
        row: row,
        box: box,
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
        font: font,
        align: align,
        row: row,
        box: box,
      );
    case 'divider':
      return DividerBlock(align: align, row: row, box: box);
    case 'spacer':
      final size = raw['size'];
      return SpacerBlock(
        size is int ? size.clamp(4, 48) : 16,
        align: align,
        row: row,
        box: box,
      );
    case 'rating':
      return RatingBlock(
        emoji: raw['kind'] == 'emoji',
        event: text('event', 64) ?? 'inapp.rated',
        label: text('label', 80),
        font: font,
        align: align,
        row: row,
        box: box,
      );
    case 'countdown':
      final until = DateTime.tryParse(raw['until'] as String? ?? '');
      return until == null
          ? null
          : CountdownBlock(
              until: until,
              label: text('label', 80),
              font: font,
              align: align,
              row: row,
              box: box,
            );
    case 'code':
      final code = text('code', 40);
      return code == null
          ? null
          : CodeBlock(
              code: code,
              label: text('label', 80),
              font: font,
              align: align,
              row: row,
              box: box,
            );
  }
  return null;
}

Hotspot? _hotspot(Object? raw) {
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
