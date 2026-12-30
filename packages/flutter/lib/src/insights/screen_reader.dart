import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'engage_marker.dart';
import 'own_screens.dart';

final _errorWords = RegExp(
  r'\b(error|failed|failure|invalid|unable|wrong|declined|insufficient|try again|not found|denied|expired|incorrect|required|unavailable|timed out|could not|couldn.t|cannot|can.t)\b',
  caseSensitive: false,
);

Set<RenderObject> _onstage() {
  final out = <RenderObject>{};
  void visit(RenderObject o) {
    out.add(o);
    o.visitChildrenForSemantics(visit);
  }

  for (final view in RendererBinding.instance.renderViews) {
    visit(view);
  }
  return out;
}

bool _tappable(Widget w) =>
    w is ButtonStyleButton ||
    w is IconButton ||
    w is FloatingActionButton ||
    w is CupertinoButton ||
    (w is ListTile && w.onTap != null) ||
    (w is InkWell && w.onTap != null) ||
    (w is GestureDetector && w.onTap != null);

String? _tooltip(Widget w) => switch (w) {
  IconButton(:final tooltip) => tooltip,
  FloatingActionButton(:final tooltip) => tooltip,
  _ => null,
};

class _Reader {
  _Reader(this.onstage, this.maxElements);

  final Set<RenderObject> onstage;
  final int maxElements;
  int visited = 0;
  String? title;
  String? dialog;
  final texts = <String>[];
  final buttons = <String>[];
  final fields = <ScreenField>[];
  final errors = <ScreenError>[];
  int images = 0;
  int items = 0;
  List<String>? collecting;
  bool inTitle = false;
  String? surface;
  List<String>? surfaceTexts;

  bool _visible(Element e) {
    final r = e.renderObject;
    return r == null || onstage.contains(r);
  }

  void _text(String raw, Element e) {
    final text = raw.trim();
    if (text.isEmpty) return;
    if (inTitle && title == null) {
      title = text;
      return;
    }
    surfaceTexts?.add(text);
    final target = collecting;
    if (target != null) {
      target.add(text);
      return;
    }
    texts.add(text);
    final style = (e.widget as RichText).text.style;
    final errorColor = Theme.of(e).colorScheme.error;
    if (style?.color != null && style!.color == errorColor) {
      errors.add(ScreenError(where: 'inline', message: text));
    }
  }

  void _within(Element e, void Function() before, void Function() after) {
    before();
    e.visitChildren(visit);
    after();
  }

  void _field(Element e, TextField w) {
    final d = w.decoration;
    final label =
        [d?.labelText, d?.hintText].whereType<String>().firstOrNull ?? 'Field';
    var filled = w.controller?.text.isNotEmpty ?? false;
    void find(Element c) {
      final cw = c.widget;
      if (cw is EditableText) filled = cw.controller.text.isNotEmpty;
      c.visitChildren(find);
    }

    if (w.controller == null) e.visitChildren(find);
    final error = d?.errorText;
    fields.add(ScreenField(label: label, filled: filled, error: error));
    if (error != null && error.isNotEmpty) {
      errors.add(ScreenError(where: 'field', message: error, field: label));
    }
  }

  void _surface(Element e, String where) {
    final saved = surfaceTexts;
    final mine = <String>[];
    _within(e, () => surfaceTexts = mine, () => surfaceTexts = saved);
    if (mine.isEmpty) return;
    if (where == 'dialog') dialog = mine.first;
    final message = mine.join(' ');
    if (_errorWords.hasMatch(message)) {
      errors.add(ScreenError(where: where, message: message));
    }
  }

  void visit(Element e) {
    if (++visited > maxElements) return;
    final w = e.widget;
    if (w is EngageSensitive || holdsConversation(w)) return;
    if (w is Offstage && w.offstage) return;
    if (w is Opacity && w.opacity == 0) return;
    if (!_visible(e)) {
      e.visitChildren(visit);
      return;
    }
    if (w is EditableText) return;
    if (w is TextField) {
      _field(e, w);
      return;
    }
    if (w is AppBar || w is SliverAppBar || w is CupertinoNavigationBar) {
      _within(e, () => inTitle = true, () => inTitle = false);
      return;
    }
    if (w is AlertDialog || w is CupertinoAlertDialog || w is Dialog) {
      _surface(e, 'dialog');
      return;
    }
    if (w is SnackBar) {
      _surface(e, 'snackbar');
      return;
    }
    if (w is MaterialBanner) {
      _surface(e, 'banner');
      return;
    }
    if (w is Image) images += 1;
    if (w is ListTile || w is Card) items += 1;
    if (w is RichText) {
      _text(w.text.toPlainText(), e);
      return;
    }
    if (collecting == null && _tappable(w)) {
      final label = <String>[];
      _within(e, () => collecting = label, () => collecting = null);
      final name = label.isNotEmpty ? label.join(' ') : _tooltip(w);
      if (name != null && name.trim().isNotEmpty) buttons.add(name);
      return;
    }
    e.visitChildren(visit);
  }
}

/// Reads what is on screen right now, in words: the app bar title, visible
/// text, buttons, form fields (filled or not, never their values), errors
/// shown under fields or in dialogs, snack bars and banners, and counts of
/// images and list items. Covered routes, hidden widgets and anything inside
/// [EngageSensitive] or the SDK's chat screens are skipped, and the result is masked before it leaves
/// the device.
ScreenDigest readScreen({int maxElements = 8000}) {
  final root = WidgetsBinding.instance.rootElement;
  if (root == null) return ScreenDigest();
  final reader = _Reader(_onstage(), maxElements);
  root.visitChildren(reader.visit);
  return ScreenDigest(
    title: reader.title,
    texts: reader.texts,
    buttons: reader.buttons,
    fields: reader.fields,
    errors: reader.errors,
    images: reader.images,
    listItems: reader.items,
    dialog: reader.dialog,
  );
}
