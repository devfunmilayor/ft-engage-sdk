import 'dart:math';

import '../in_app_design.dart';
import 'env.dart';
import 'look.dart';

EngageFrame resolveFrame(InAppDesign design, EngageLookEnv env) {
  final window = env.width < 600
      ? EngageWindow.compact
      : env.width < 840
      ? EngageWindow.medium
      : EngageWindow.expanded;
  final short = env.height < 480;
  final layout = design.layout;
  final asked = EngagePlace.values
      .take(3)
      .where((p) => p.name == design.position)
      .firstOrNull;
  num fit(num max) => min(env.width - 32, max);
  final dialog = fit(switch (window) {
    EngageWindow.compact => 420,
    EngageWindow.medium => 480,
    EngageWindow.expanded => 560,
  });
  final expanded = window == EngageWindow.expanded;

  var presentation = EngagePresentation.dialog;
  num width = dialog;
  var place = asked ?? EngagePlace.center;
  switch (layout) {
    case InAppDesignLayout.sheet:
      presentation = expanded
          ? EngagePresentation.dialog
          : EngagePresentation.sheet;
      width = expanded ? fit(560) : min(env.width, 560);
      if (window == EngageWindow.compact) width = env.width;
      place = expanded ? EngagePlace.center : EngagePlace.bottom;
    case InAppDesignLayout.fullscreen:
      presentation = expanded
          ? EngagePresentation.dialog
          : EngagePresentation.full;
      width = expanded ? fit(720) : env.width;
      place = EngagePlace.center;
    case InAppDesignLayout.banner:
      presentation = EngagePresentation.banner;
      width = fit(switch (window) {
        EngageWindow.compact => env.width,
        EngageWindow.medium => 560,
        EngageWindow.expanded => 420,
      });
      final bottom = !short && asked == EngagePlace.bottom;
      place = expanded
          ? (bottom ? EngagePlace.bottomEnd : EngagePlace.topEnd)
          : (bottom ? EngagePlace.bottom : EngagePlace.top);
    case InAppDesignLayout.modal:
    case InAppDesignLayout.carousel:
    case InAppDesignLayout.image:
    case InAppDesignLayout.custom:
      break;
  }
  return EngageFrame(
    window: window,
    short: short,
    presentation: presentation,
    width: width,
    place: place,
    imageBeside:
        short &&
        (layout == InAppDesignLayout.modal ||
            layout == InAppDesignLayout.carousel ||
            layout == InAppDesignLayout.fullscreen),
    maxLines: short && layout == InAppDesignLayout.banner ? 2 : null,
    stackButtons: env.textScale >= 1.3,
  );
}

List<EngagePageLook> resolvePages(InAppDesign design, EngageFrame frame) => [
  for (final page in design.pages)
    EngagePageLook(_rows(page.blocks, frame), [
      for (final b in page.blocks) b.align?.name,
    ]),
];

List<EngageRow> _rows(List<InAppBlock> blocks, EngageFrame frame) {
  final groups = <List<int>>[];
  for (var i = 0; i < blocks.length; i++) {
    final row = blocks[i].row;
    final joins =
        row != null &&
        i > 0 &&
        blocks[i - 1].row == row &&
        groups.last.length < 3;
    joins ? groups.last.add(i) : groups.add([i]);
  }
  return [
    for (final g in groups)
      EngageRow(
        g,
        stacked:
            g.length > 1 &&
            frame.stackButtons &&
            (frame.window == EngageWindow.compact ||
                g.any((i) => blocks[i] is ButtonBlock)),
      ),
  ];
}
