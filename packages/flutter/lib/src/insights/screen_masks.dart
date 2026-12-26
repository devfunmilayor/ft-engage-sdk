import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'engage_marker.dart';
import 'screen_walk.dart';
import 'skeleton_paint.dart';

/// What a text field asks for, read from its widgets.
class FieldHint {
  const FieldHint({
    this.label = '',
    this.obscured = false,
    this.secret = false,
    this.box,
    this.entry = false,
    this.customKeys = false,
    this.radius = 8,
  });

  /// The corner radius of the field as the app draws it.
  final double radius;

  /// The decorated box around the field, when the app draws one.
  final RenderBox? box;

  /// A password, PIN or one-time code is typed here.
  final bool entry;

  /// The field is filled from keys the app draws itself.
  final bool customKeys;

  final String label;
  final bool obscured;

  /// The keyboard or autofill says it holds a password, code, phone or email.
  final bool secret;
}

const _secretFill = [
  'password',
  'oneTimeCode',
  'creditCard',
  'telephone',
  'email',
  'birthday',
];

bool _secretInput(EditableText field) {
  final type = field.keyboardType;
  if (type == TextInputType.visiblePassword ||
      type == TextInputType.phone ||
      type == TextInputType.emailAddress) {
    return true;
  }
  return (field.autofillHints ?? const []).any(
    (hint) =>
        _secretFill.any((s) => hint.toLowerCase().contains(s.toLowerCase())),
  );
}

bool _entryInput(EditableText field) =>
    field.obscureText ||
    field.keyboardType == TextInputType.visiblePassword ||
    (field.autofillHints ?? const []).any((hint) {
      final h = hint.toLowerCase();
      return h.contains('password') || h.contains('onetimecode');
    });

/// The hints of every text field under [root], by the object that paints it.
Map<RenderEditable, FieldHint> fieldHints(Element root) {
  final hints = <RenderEditable, FieldHint>{};
  void visit(Element element) {
    final widget = element.widget;
    if (widget is EditableText) {
      final words = <String>[];
      RenderBox? around;
      var radius = 8.0;
      void take(Element e) {
        final found = e.renderObject;
        if (found is RenderBox) around = found;
      }

      element.visitAncestorElements((above) {
        final parent = above.widget;
        if (parent is InputDecorator) {
          take(above);
          final border =
              parent.decoration.border ??
              parent.decoration.enabledBorder ??
              Theme.of(above).inputDecorationTheme.border;
          radius = border is OutlineInputBorder
              ? border.borderRadius.topLeft.x
              : 4;
          final d = parent.decoration;
          words.addAll([
            ?d.labelText,
            ?d.hintText,
            if (d.label case final Text t) ?t.data,
          ]);
          return false;
        }
        if (parent is CupertinoTextField) {
          take(above);
          words.add(parent.placeholder ?? '');
          return false;
        }
        return true;
      });
      RenderEditable? painted;
      void find(RenderObject object) {
        if (object is RenderEditable) painted = object;
        if (painted == null) object.visitChildren(find);
      }

      final box = element.renderObject;
      if (box != null) find(box);
      if (painted case final target?) {
        hints[target] = FieldHint(
          label: words.join(' '),
          obscured: widget.obscureText,
          secret: _secretInput(widget),
          box: around,
          radius: radius,
          entry: _entryInput(widget) || secretEntry(words.join(' ')),
          customKeys:
              widget.readOnly || widget.keyboardType == TextInputType.none,
        );
      }
    }
    element.visitChildren(visit);
  }

  visit(root);
  return hints;
}

class ScreenMasks {
  const ScreenMasks(
    this.areas, {
    this.secret = false,
    this.zones = const [],
    this.marked = const [],
    this.keysUnknown = false,
  });

  final List<MaskArea> areas;

  List<Rect> get rects => [for (final a in areas) a.rect];

  /// Where secrets are entered: secure fields, keypads and marked areas.
  final List<Rect> zones;

  /// Areas the app marked sensitive or secure.
  final List<Rect> marked;

  /// The screen asks for a secret and where it is typed could not be found.
  final bool keysUnknown;

  /// The screen asks for a password, PIN or code.
  final bool secret;
}

bool _outside(RenderObject object) =>
    object is PlatformViewRenderBox ||
    object is RenderAndroidView ||
    object is RenderUiKitView ||
    object is TextureBox;

/// Covers only what is sensitive: the matching characters of on-screen text,
/// sensitive text fields and anything marked [MarkerKind.sensitive]. Platform
/// views and textures cannot be read, so they are covered too.
ScreenMasks sensitiveMasks(
  RenderObject root, {
  Map<RenderEditable, FieldHint> hints = const {},
  Element? elements,
  bool secretName = false,
  bool showAmounts = false,
}) {
  final walk = PaintedWalk(elements);
  final areas = <MaskArea>[];
  final visibleFields = <RenderEditable>{};
  final fieldClips = <RenderEditable, Rect>{};
  final marked = <Rect>[];
  final zones = <Rect>[];
  final texts = <(RenderParagraph, Rect, String)>[];
  final pressable = <RenderParagraph>{};
  final fields = <(RenderEditable, Rect)>[];
  void visit(RenderObject object, Rect? clip, bool tappable, bool shown) {
    var open = shown;
    final pressed = tappable || _pressable(object);
    if (object is RenderBox && object.hasSize && object.attached) {
      Rect place(Rect local) {
        final at = MatrixUtils.transformRect(
          object.getTransformTo(root),
          local,
        );
        return clip == null ? at : at.intersect(clip);
      }

      final rect = place(Offset.zero & object.size);
      final out = rect.width < 0 || rect.height < 0;
      if (object is RenderEngageMarker && !out) {
        if (object.kind == MarkerKind.sensitive ||
            object.kind == MarkerKind.secure) {
          areas.add(
            MaskArea(
              rect,
              object.kind == MarkerKind.secure
                  ? MaskKind.keypad
                  : MaskKind.surface,
            ),
          );
          marked.add(rect);
          zones.add(rect);
          return;
        }
        if (object.kind == MarkerKind.visible) open = true;
      }
      if (_outside(object) && !out) {
        areas.add(MaskArea(rect, MaskKind.surface));
        return;
      }
      if (object is RenderEditable && !out) {
        fields.add((object, rect));
        if (clip != null) fieldClips[object] = clip;
        if (open) visibleFields.add(object);
        return;
      }
      if (object is RenderParagraph && !out) {
        final text = object.text.toPlainText();
        texts.add((object, rect, text));
        if (pressed) pressable.add(object);
        void cover((int, int) span, MaskKind kind) {
          final (start, end) = span;
          final boxes = object.getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: end),
          );
          areas.addAll(
            boxes
                .map((b) => place(b.toRect()))
                .where((r) => r.width > 0 && r.height > 0)
                .map((r) => MaskArea(r, kind)),
          );
        }

        final secrets = sensitiveSpans(text);
        for (final span in secrets) {
          cover(span, _isCard(text, span) ? MaskKind.card : MaskKind.text);
        }
        if (!showAmounts && !open) {
          for (final span in amountSpans(text)) {
            if (!secrets.any((s) => span.$1 < s.$2 && s.$1 < span.$2)) {
              cover(span, MaskKind.amount);
            }
          }
        }
      }
    }
    walk.children(object, (child) {
      final own = walk.clip(object, child, root);
      visit(
        child,
        own == null ? clip : (clip == null ? own : clip.intersect(own)),
        pressed,
        open,
      );
    });
  }

  visit(root, null, false, false);
  final secret = secretName || texts.any((t) => secretText(t.$3));
  var entryFound = false;
  for (final (field, rect) in fields) {
    final hint = hints[field] ?? const FieldHint();
    var label = hint.label;
    if (label.trim().isEmpty) {
      label = [
        for (final (_, at, text) in texts)
          if (at.bottom <= rect.top + 4 &&
              rect.top - at.bottom < 48 &&
              at.left < rect.right &&
              at.right > rect.left)
            text,
      ].join(' ');
    }
    final around = hint.box;
    final outline = around != null && around.attached && around.hasSize
        ? MatrixUtils.transformRect(
            around.getTransformTo(root),
            Offset.zero & around.size,
          )
        : rect;
    if (hint.entry || field.obscureText || secretEntry(label)) {
      zones.add(outline);
      if (!hint.customKeys) entryFound = true;
    }
    final value = field.text?.toPlainText() ?? '';
    final money =
        !showAmounts &&
        !visibleFields.contains(field) &&
        value.trim().isNotEmpty &&
        (amountLabel(label) || amountSpans(value).isNotEmpty);
    if (money ||
        hideField(
          value: value,
          label: label,
          obscured: hint.obscured || field.obscureText,
          secretKind: hint.secret,
        )) {
      var whole = outline.contains(rect.center)
          ? Rect.fromLTRB(
              outline.left,
              outline.top,
              outline.right,
              min(outline.bottom, rect.bottom + 16),
            ).expandToInclude(rect)
          : rect;
      final clip = fieldClips[field];
      if (clip != null) whole = whole.intersect(clip);
      areas.add(MaskArea(whole, MaskKind.field, hint.radius));
    }
  }
  final pad = _keypad(texts);
  if (pad != null) {
    areas.add(MaskArea(pad, MaskKind.keypad));
    zones.add(pad);
  }
  if (secret) {
    for (final (paragraph, rect, text) in texts) {
      if (!pressable.contains(paragraph) && _short.hasMatch(text)) {
        final dot = Rect.fromCenter(
          center: rect.center,
          width: rect.height,
          height: rect.height,
        );
        areas.add(MaskArea(rect.expandToInclude(dot), MaskKind.text));
      }
    }
  }
  return ScreenMasks(
    areas,
    secret: secret,
    zones: zones,
    marked: marked,
    keysUnknown: secret && pad == null && marked.isEmpty && !entryFound,
  );
}

bool _isCard(String text, (int, int) span) {
  final digits = text.substring(span.$1, span.$2).replaceAll(RegExp(r'\D'), '');
  return FieldPolicy.luhn(digits);
}

bool _pressable(RenderObject object) =>
    (object is RenderSemanticsGestureHandler && object.onTap != null) ||
    (object is RenderSemanticsAnnotations && object.properties.onTap != null);

final _short = RegExp(r'^\s*\d{1,2}\s*$');
final _key = RegExp(r'^\s*(\d)(?:\s*[A-Z]{3,4})?\s*$');

/// The area of a number pad drawn by the app: nine or more different single
/// digits, with room for the keys around them.
Rect? _keypad(List<(RenderParagraph, Rect, String)> texts) {
  final keys = <String, Rect>{};
  for (final (_, rect, text) in texts) {
    final digit = _key.firstMatch(text)?.group(1);
    if (digit != null) keys[digit] = rect;
  }
  if (keys.length < 9) return null;
  List<double> lines(double Function(Offset) axis) {
    final values = [for (final r in keys.values) axis(r.center)]..sort();
    final out = [values.first];
    for (final v in values) {
      if (v - out.last > 12) out.add(v);
    }
    return out;
  }

  final columns = lines((o) => o.dx);
  final rows = lines((o) => o.dy);
  if (columns.length < 2 || columns.length > 5) return null;
  if (rows.length < 2 || rows.length > 4) return null;
  final all = keys.values.reduce((a, b) => a.expandToInclude(b));
  final dx = (columns.last - columns.first) / (columns.length - 1);
  final dy = (rows.last - rows.first) / (rows.length - 1);
  return Rect.fromLTRB(
    all.left - dx / 2,
    all.top - dy / 2,
    all.right + dx / 2,
    all.bottom + dy / 2,
  );
}

final _word = RegExp(r'\p{L}{2,}', unicode: true);

/// The secret area a touch at [point] belongs to, or null when its position
/// may be kept. On a secret screen whose keys cannot be found, only a button
/// with a word on it keeps its position; anything else counts as the lower
/// part of the screen.
Rect? zoneAt(ScreenMasks masks, Offset point, Size size, {String? label}) {
  for (final zone in masks.zones) {
    if (zone.contains(point)) return zone;
  }
  if (!masks.keysUnknown) return null;
  if (label != null && _word.hasMatch(label)) return null;
  return Rect.fromLTRB(0, size.height * 0.4, size.width, size.height);
}
