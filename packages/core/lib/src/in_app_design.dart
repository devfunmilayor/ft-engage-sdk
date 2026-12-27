import 'in_app_block_parse.dart';
import 'in_app_blocks.dart';
import 'in_app_size.dart';
import 'in_app_style.dart';

export 'in_app_blocks.dart';
export 'in_app_style.dart'
    show InAppAnimation, InAppDarkColors, InAppDesignStyle;

enum InAppDesignLayout {
  modal,
  banner,
  sheet,
  fullscreen,
  carousel,
  image,
  custom,
}

class InAppDesign {
  const InAppDesign({
    required this.layout,
    required this.pages,
    this.position,
    this.custom,
    this.style = const InAppDesignStyle(),
    this.adapt,
    this.size,
  });

  final InAppDesignLayout layout;
  final String? position;
  final List<InAppPage> pages;
  final Map<String, Object?>? custom;
  final InAppDesignStyle style;
  final int? adapt;
  final InAppSize? size;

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
              ?parseInAppBlock(b),
          ]),
      ].where((p) => p.blocks.isNotEmpty).toList();
      if (pages.isEmpty) return null;
      return InAppDesign(
        layout: layout,
        position: raw['position'] as String?,
        pages: pages,
        custom: raw['custom'] is Map<String, dynamic>
            ? raw['custom'] as Map<String, Object?>
            : null,
        style: parseInAppStyle(raw['style']),
        adapt: raw['adapt'] == 1 ? 1 : null,
        size: InAppSize.tryParse(raw['size']),
      );
    } on Object {
      return null;
    }
  }
}
