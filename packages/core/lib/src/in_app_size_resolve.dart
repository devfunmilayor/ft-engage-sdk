import 'dart:math' as math;

import 'in_app_size.dart';

class InAppWindow {
  const InAppWindow(
    this.width,
    this.height, {
    this.safeTop = 0,
    this.safeBottom = 0,
    this.safeLeft = 0,
    this.safeRight = 0,
    this.textScale = 1,
  });

  final double width;
  final double height;
  final double safeTop;
  final double safeBottom;
  final double safeLeft;
  final double safeRight;
  final double textScale;
}

class InAppFrameSize {
  const InAppFrameSize({
    required this.maxWidth,
    required this.maxHeight,
    required this.margin,
    this.width,
    this.height,
    this.radius,
    this.padding,
    this.position,
    this.fit,
    this.aspect,
  });

  final int maxWidth;
  final int maxHeight;

  final int margin;
  final int? width;
  final int? height;
  final int? radius;
  final int? padding;
  final String? position;
  final String? fit;
  final double? aspect;

  Map<String, Object?> toJson() => {
    'width': width,
    'height': height,
    'maxWidth': maxWidth,
    'maxHeight': maxHeight,
    'margin': margin,
    'radius': radius,
    'padding': padding,
    'position': position,
    'fit': fit,
    'aspect': aspect,
  };
}

InAppFrameSize? resolveInAppSize(
  InAppSize? size,
  String layout,
  InAppWindow window,
) {
  final box = size?.boxFor(window.width);
  if (box == null || box.isEmpty) return null;
  final roomW = math
      .max(0, (window.width - window.safeLeft - window.safeRight))
      .floor();
  final roomH = math
      .max(0, (window.height - window.safeTop - window.safeBottom))
      .floor();
  final share = layout == 'banner'
      ? 0.5
      : layout == 'sheet'
      ? 0.92
      : 1.0;
  final capH = (roomH * share).floor();
  int? width;
  if (box.width case final axis?) {
    width = math.min(roomW, math.max(axis.points(roomW), math.min(200, roomW)));
  }
  final margin = layout == 'sheet' || layout == 'fullscreen'
      ? 0
      : width == null
      ? 16
      : math.min(16, (roomW - width) ~/ 2);
  int? height;
  if (box.height case final axis?) {
    var h = axis.points(roomH);
    if (layout != 'image') {
      h = (h * math.min(2.0, math.max(1.0, window.textScale)) + 0.5).floor();
    }
    final floor = math.min(layout == 'banner' ? 64 : 120, capH);
    height = math.min(math.min(capH, roomH - margin * 2), math.max(h, floor));
  }
  final padding = box.padding;
  return InAppFrameSize(
    width: width,
    height: height,
    maxWidth: roomW,
    maxHeight: capH,
    margin: margin,
    radius: box.radius,
    padding: padding == null ? null : math.min(padding, (width ?? roomW) ~/ 8),
    position: layout == 'sheet' || layout == 'fullscreen' ? null : box.position,
    fit: box.fit,
    aspect: box.aspect,
  );
}
