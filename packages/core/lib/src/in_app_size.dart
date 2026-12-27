import 'dart:math' as math;

const inAppWideFrom = 600;

class InAppAxis {
  const InAppAxis(this.pct, {this.min, this.max});
  final int pct;
  final int? min;
  final int? max;

  static InAppAxis? tryParse(Object? raw, {required int lowest}) {
    if (raw is! Map) return null;
    final pct = _whole(raw['pct'], lowest, 100);
    if (pct == null) return null;
    return InAppAxis(
      pct,
      min: _whole(raw['min'], 44, 1200),
      max: _whole(raw['max'], 44, 1600),
    );
  }

  Map<String, Object?> toJson() => {'pct': pct, 'min': ?min, 'max': ?max};

  int points(num room) {
    var v = (room * pct / 100 + 0.5).floor();
    if (min case final m?) v = math.max(v, m);
    if (this.max case final m?) v = v > m ? m : v;
    return v;
  }
}

int? _whole(Object? v, int low, int high) =>
    v is num && v.isFinite ? math.min(high, math.max(low, v.round())) : null;

class InAppBox {
  const InAppBox({
    this.width,
    this.height,
    this.radius,
    this.padding,
    this.position,
    this.fit,
    this.aspect,
  });

  final InAppAxis? width;
  final InAppAxis? height;
  final int? radius;
  final int? padding;
  final String? position;
  final String? fit;
  final double? aspect;

  bool get isEmpty => toJson().isEmpty;

  static InAppBox parse(Object? raw) {
    if (raw is! Map) return const InAppBox();
    final position = raw['position'];
    final fit = raw['fit'];
    final aspect = raw['aspect'];
    return InAppBox(
      width: InAppAxis.tryParse(raw['width'], lowest: 20),
      height: InAppAxis.tryParse(raw['height'], lowest: 10),
      radius: _whole(raw['radius'], 0, 48),
      padding: _whole(raw['padding'], 0, 48),
      position: const ['top', 'center', 'bottom'].contains(position)
          ? position as String
          : null,
      fit: fit == 'cover' || fit == 'contain' ? fit as String : null,
      aspect: aspect is num && aspect.isFinite
          ? math.min(4.0, math.max(0.5, aspect.toDouble()))
          : null,
    );
  }

  InAppBox over(InAppBox base) => InAppBox(
    width: width ?? base.width,
    height: height ?? base.height,
    radius: radius ?? base.radius,
    padding: padding ?? base.padding,
    position: position ?? base.position,
    fit: fit ?? base.fit,
    aspect: aspect ?? base.aspect,
  );

  Map<String, Object?> toJson() => {
    'width': ?width?.toJson(),
    'height': ?height?.toJson(),
    'radius': ?radius,
    'padding': ?padding,
    'position': ?position,
    'fit': ?fit,
    'aspect': ?aspect,
  };
}

class InAppSize {
  const InAppSize({
    this.phone = const InAppBox(),
    this.wide = const InAppBox(),
  });

  final InAppBox phone;
  final InAppBox wide;

  bool get isEmpty => phone.isEmpty && wide.isEmpty;

  static InAppSize? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final size = InAppSize(
      phone: InAppBox.parse(raw['phone']),
      wide: InAppBox.parse(raw['wide']),
    );
    return size.isEmpty ? null : size;
  }

  InAppBox boxFor(num windowWidth) =>
      windowWidth >= inAppWideFrom ? wide.over(phone) : phone;

  Map<String, Object?> toJson() => {
    if (!phone.isEmpty) 'phone': phone.toJson(),
    if (!wide.isEmpty) 'wide': wide.toJson(),
  };
}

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

  /// Space kept between the box and the edges of the safe area.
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
  final roomW = math.max(0, (window.width - window.safeLeft - window.safeRight))
      .floor();
  final roomH = math.max(0, (window.height - window.safeTop - window.safeBottom))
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
