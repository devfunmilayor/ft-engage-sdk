import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart' show Element;
import 'package:ft_engage_core/ft_engage_core.dart';

import 'engage_marker.dart';
import 'screen_masks.dart';
import 'screen_walk.dart';
import 'skeleton_paint.dart';

final _space = RegExp(r'\s+');

bool _holdsPersonalData(String text) {
  final plain = text.replaceAll(_space, ' ').trim();
  if (plain.isEmpty) return false;
  return redactText(plain, max: 100000) != plain;
}

bool _alwaysHidden(RenderObject object, {bool shown = false}) =>
    (object is RenderEditable && !(shown && _safeToShow(object))) ||
    object is PlatformViewRenderBox ||
    object is RenderAndroidView ||
    object is RenderUiKitView ||
    object is TextureBox;

bool _safeToShow(RenderEditable field) =>
    !field.obscureText && !_holdsPersonalData(field.text?.toPlainText() ?? '');

/// The areas to paint over before a frame leaves the device, in the
/// coordinates of [root]. Default-deny: text inputs, secure fields, anything
/// marked sensitive, platform views (web views, maps) and textures (video,
/// camera) are always covered, and visible text that holds personal data is
/// covered at the default level.
List<Rect> maskRects(
  RenderObject root,
  PrivacyLevel level, {
  Element? elements,
}) {
  if (level == PrivacyLevel.sensitive) {
    return sensitiveMasks(root, elements: elements).rects;
  }
  final walk = PaintedWalk(elements);
  final rects = <Rect>[];
  void visit(RenderObject object, [bool shown = false]) {
    if (object is RenderBox && object.hasSize && object.attached) {
      final rect = MatrixUtils.transformRect(
        object.getTransformTo(root),
        Offset.zero & object.size,
      );
      if (object is RenderEngageMarker && object.kind == MarkerKind.sensitive) {
        rects.add(rect);
        return;
      }
      if (_alwaysHidden(object, shown: shown)) {
        rects.add(rect);
        return;
      }
      if (object is RenderEngageMarker && object.kind == MarkerKind.visible) {
        walk.children(object, (child) => visit(child, true));
        return;
      }
      if (object is RenderParagraph) {
        final cover =
            level != PrivacyLevel.inputs ||
            _holdsPersonalData(object.text.toPlainText());
        if (cover) rects.add(rect);
      } else if (level == PrivacyLevel.structure && object is RenderImage) {
        rects.add(rect);
      }
    }
    walk.children(object, (child) => visit(child, shown));
  }

  visit(root);
  return rects;
}

/// Takes a masked picture of [boundary]. Returns null, and sends nothing,
/// when the masking fails or takes longer than the budget.
Future<CapturedFrame?> captureFrame(
  RenderRepaintBoundary boundary,
  FrameConfig config, {
  Element? elements,
  bool showAmounts = false,
}) async {
  if (!boundary.attached || !boundary.hasSize || boundary.size.isEmpty) {
    return null;
  }
  final watch = Stopwatch()..start();
  final List<MaskArea> masks;
  try {
    if (config.level == PrivacyLevel.sensitive) {
      final found = sensitiveMasks(
        boundary,
        hints: elements == null ? const {} : fieldHints(elements),
        elements: elements,
        showAmounts: showAmounts,
      );
      masks = found.areas;
    } else {
      masks = [
        for (final r in maskRects(boundary, config.level, elements: elements))
          MaskArea(r, MaskKind.surface),
      ];
    }
  } on Object {
    return null;
  }
  if (watch.elapsed > config.maskBudget) return null;
  final ratio = config.width / boundary.size.width;
  ui.Image? raw;
  ui.Image? masked;
  ui.Image? small;
  try {
    raw = await boundary.toImage(pixelRatio: ratio);
    final width = raw.width;
    final height = raw.height;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..drawImage(raw, Offset.zero, Paint());
    final pixels = await raw.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (pixels == null) return null;
    final shapes = paintSkeletons(
      canvas,
      masks,
      pixels: pixels,
      width: width,
      height: height,
      ratio: ratio,
    );
    masked = await recorder.endRecording().toImage(width, height);
    final png = await masked.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) return null;
    final tiny = ui.PictureRecorder();
    Canvas(tiny).drawImageRect(
      masked,
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      const Rect.fromLTWH(0, 0, 8, 8),
      Paint()..filterQuality = FilterQuality.medium,
    );
    small = await tiny.endRecording().toImage(8, 8);
    final rgba = await small.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (rgba == null) return null;
    final grey = [
      for (var i = 0; i < 64; i++)
        (rgba.getUint8(i * 4) * 3 +
                rgba.getUint8(i * 4 + 1) * 6 +
                rgba.getUint8(i * 4 + 2)) ~/
            10,
    ];
    return CapturedFrame(
      bytes: png.buffer.asUint8List(),
      mime: 'image/png',
      width: width,
      height: height,
      hash: averageHash(grey),
      masks: shapes,
    );
  } on Object {
    return null;
  } finally {
    raw?.dispose();
    masked?.dispose();
    small?.dispose();
  }
}
