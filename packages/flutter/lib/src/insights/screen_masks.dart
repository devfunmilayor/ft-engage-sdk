import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'engage_marker.dart';

/// What a text field asks for, read from its widgets.
class FieldHint {
  const FieldHint({
    this.label = '',
    this.obscured = false,
    this.secret = false,
  });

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

/// The hints of every text field under [root], by the object that paints it.
Map<RenderEditable, FieldHint> fieldHints(Element root) {
  final hints = <RenderEditable, FieldHint>{};
  void visit(Element element) {
    final widget = element.widget;
    if (widget is EditableText) {
      final words = <String>[];
      element.visitAncestorElements((above) {
        final parent = above.widget;
        if (parent is InputDecorator) {
          final d = parent.decoration;
          words.addAll([
            ?d.labelText,
            ?d.hintText,
            if (d.label case final Text t) ?t.data,
          ]);
          return false;
        }
        if (parent is CupertinoTextField) {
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
        );
      }
    }
    element.visitChildren(visit);
  }

  visit(root);
  return hints;
}

class ScreenMasks {
  const ScreenMasks(this.rects, {this.secret = false});

  final List<Rect> rects;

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
}) {
  final rects = <Rect>[];
  final texts = <(RenderParagraph, Rect, String)>[];
  final fields = <(RenderEditable, Rect)>[];
  void visit(RenderObject object, bool shown) {
    if (object is RenderOffstage && object.offstage) return;
    var open = shown;
    if (object is RenderBox && object.hasSize && object.attached) {
      Rect place(Rect local) =>
          MatrixUtils.transformRect(object.getTransformTo(root), local);
      final rect = place(Offset.zero & object.size);
      if (object is RenderEngageMarker) {
        if (object.kind == MarkerKind.sensitive) {
          rects.add(rect);
          return;
        }
        if (object.kind == MarkerKind.visible) open = true;
      }
      if (_outside(object)) {
        rects.add(rect);
        return;
      }
      if (object is RenderEditable) {
        fields.add((object, rect));
        return;
      }
      if (object is RenderParagraph) {
        final text = object.text.toPlainText();
        texts.add((object, rect, text));
        for (final (start, end)
            in open ? const <(int, int)>[] : sensitiveSpans(text)) {
          final boxes = object.getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: end),
          );
          rects.addAll(boxes.map((b) => place(b.toRect())));
        }
      }
    }
    object.visitChildren((child) => visit(child, open));
  }

  visit(root, false);
  final secret = texts.any((t) => secretText(t.$3));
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
    if (hideField(
      value: field.text?.toPlainText() ?? '',
      label: label,
      obscured: hint.obscured || field.obscureText,
      secretKind: hint.secret,
    )) {
      rects.add(rect);
    }
  }
  if (secret) {
    for (final (_, rect, text) in texts) {
      if (RegExp(r'^\s*\d{1,2}\s*$').hasMatch(text)) rects.add(rect);
    }
  }
  return ScreenMasks(rects, secret: secret);
}
