import 'dart:math' as math;

import 'in_app_size.dart';

/// The size asked for one block: width in points or as a share of its room,
/// height in points, how a picture fills it, and the space above it.
class InAppElementBox {
  const InAppElementBox({
    this.width,
    this.widthPct,
    this.height,
    this.fit,
    this.gap,
  });

  final int? width;
  final int? widthPct;
  final int? height;
  final String? fit;
  final int? gap;

  bool get isEmpty =>
      width == null &&
      widthPct == null &&
      height == null &&
      fit == null &&
      gap == null;

  static InAppElementBox parse(Object? raw) {
    if (raw is! Map) return const InAppElementBox();
    int? whole(String key, int low, int high) {
      final v = raw[key];
      return v is num && v.isFinite
          ? math.min(high, math.max(low, v.round()))
          : null;
    }

    final fit = raw['fit'];
    final width = whole('width', 24, 1600);
    return InAppElementBox(
      width: width,
      widthPct: width == null ? whole('widthPct', 5, 100) : null,
      height: whole('height', 1, 1200),
      fit: fit == 'cover' || fit == 'contain' ? fit as String : null,
      gap: whole('gap', 0, 64),
    );
  }

  InAppElementBox over(InAppElementBox base) {
    final own = width != null || widthPct != null;
    return InAppElementBox(
      width: own ? width : base.width,
      widthPct: own ? widthPct : base.widthPct,
      height: height ?? base.height,
      fit: fit ?? base.fit,
      gap: gap ?? base.gap,
    );
  }

  Map<String, Object?> toJson() => {
    'width': ?width,
    'widthPct': ?widthPct,
    'height': ?height,
    'fit': ?fit,
    'gap': ?gap,
  };
}

/// One block's sizes for phones and for wide windows.
class InAppBlockBox {
  const InAppBlockBox({
    this.phone = const InAppElementBox(),
    this.wide = const InAppElementBox(),
  });

  final InAppElementBox phone;
  final InAppElementBox wide;

  static InAppBlockBox? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final box = InAppBlockBox(
      phone: InAppElementBox.parse(raw['phone']),
      wide: InAppElementBox.parse(raw['wide']),
    );
    return box.phone.isEmpty && box.wide.isEmpty ? null : box;
  }

  InAppElementBox boxFor(num windowWidth) =>
      windowWidth >= inAppWideFrom ? wide.over(phone) : phone;
}

/// What a block is drawn at. Null fields are drawn as they always were.
class InAppElementSize {
  const InAppElementSize({this.width, this.height, this.fit, this.gap});

  final int? width;
  final int? height;
  final String? fit;
  final int? gap;

  Map<String, Object?> toJson() => {
    'width': width,
    'height': height,
    'fit': fit,
    'gap': gap,
  };
}

const _textBlocks = {
  'heading',
  'text',
  'button',
  'rating',
  'countdown',
  'code',
};

/// Sizes one [type] of block in [room] points of width. Never wider than the
/// room; a picture narrowed by it keeps its shape; blocks with words grow
/// their height with the person's text size, up to twice.
InAppElementSize? resolveElementSize(
  InAppBlockBox? box, {
  required String type,
  required double windowWidth,
  required double room,
  double textScale = 1,
}) {
  final own = box?.boxFor(windowWidth);
  if (own == null || own.isEmpty) return null;
  final space = math.max(0, room.floor());
  final asked =
      own.width ??
      (own.widthPct == null
          ? null
          : (space * own.widthPct! / 100 + 0.5).floor());
  final width = asked == null
      ? null
      : math.max(math.min(asked, space), math.min(24, space));
  var height = own.height;
  if (height != null) {
    if (type == 'image' && asked != null && width! < asked) {
      height = math.max(1, (height * width / asked + 0.5).floor());
    }
    if (_textBlocks.contains(type)) {
      height = (height * math.min(2.0, math.max(1.0, textScale)) + 0.5).floor();
    }
  }
  return InAppElementSize(
    width: width,
    height: height,
    fit: own.fit,
    gap: own.gap,
  );
}
