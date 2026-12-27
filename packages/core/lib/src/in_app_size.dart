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
