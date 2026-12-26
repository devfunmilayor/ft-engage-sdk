import 'color.dart';

class EngageColors {
  const EngageColors({
    required this.surface,
    required this.onSurface,
    required this.muted,
    required this.outline,
    required this.primary,
    required this.onPrimary,
    required this.accentText,
  });

  final int surface;
  final int onSurface;
  final int muted;
  final int outline;
  final int primary;
  final int onPrimary;
  final int accentText;

  Map<String, Object> toJson() => {
    'surface': hexColor(surface),
    'onSurface': hexColor(onSurface),
    'muted': hexColor(muted),
    'outline': hexColor(outline),
    'primary': hexColor(primary),
    'onPrimary': hexColor(onPrimary),
    'accentText': hexColor(accentText),
  };
}

enum EngageWindow { compact, medium, expanded }

enum EngagePresentation { dialog, sheet, full, banner }

enum EngagePlace { top, center, bottom, topEnd, bottomEnd }

class EngageFrame {
  const EngageFrame({
    required this.window,
    required this.short,
    required this.presentation,
    required this.width,
    required this.place,
    required this.imageBeside,
    required this.maxLines,
    required this.stackButtons,
  });

  final EngageWindow window;
  final bool short;
  final EngagePresentation presentation;
  final num width;
  final EngagePlace place;
  final bool imageBeside;
  final int? maxLines;
  final bool stackButtons;

  Map<String, Object?> toJson() => {
    'window': window.name,
    'short': short,
    'presentation': presentation.name,
    'width': width,
    'place': place.name,
    'imageBeside': imageBeside,
    'maxLines': maxLines,
    'stackButtons': stackButtons,
  };
}

class EngageRow {
  const EngageRow(this.blocks, {this.stacked = false});

  final List<int> blocks;
  final bool stacked;

  Map<String, Object> toJson() => {'blocks': blocks, 'stacked': stacked};
}

class EngagePageLook {
  const EngagePageLook(this.rows, this.aligns);

  final List<EngageRow> rows;
  final List<String?> aligns;

  Map<String, Object> toJson() => {
    'rows': [for (final r in rows) r.toJson()],
    'aligns': aligns,
  };
}

class EngageLook {
  const EngageLook({
    required this.colors,
    required this.primaryOutline,
    required this.cardRadius,
    required this.buttonRadius,
    required this.buttonHeight,
    required this.font,
    required this.headingFont,
    required this.baseSize,
    required this.space,
    required this.frame,
    required this.pages,
    required this.motion,
    required this.rtl,
    required this.textScale,
    required this.dark,
  });

  final EngageColors colors;
  final bool primaryOutline;
  final num cardRadius;
  final num buttonRadius;
  final num buttonHeight;
  final String? font;
  final String? headingFont;
  final num baseSize;
  final num space;
  final EngageFrame frame;
  final List<EngagePageLook> pages;
  final String motion;
  final bool rtl;
  final num textScale;
  final bool dark;

  Map<String, Object?> toJson() => {
    'colors': colors.toJson(),
    'primaryOutline': primaryOutline,
    'shape': {
      'card': cardRadius,
      'button': buttonRadius,
      'buttonHeight': buttonHeight,
    },
    'font': {'family': font, 'heading': headingFont, 'baseSize': baseSize},
    'space': space,
    'frame': frame.toJson(),
    'pages': [for (final p in pages) p.toJson()],
    'motion': motion,
    'dir': rtl ? 'rtl' : 'ltr',
    'textScale': textScale,
    'dark': dark,
  };
}
