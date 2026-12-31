import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

final errorWords = RegExp(
  r'\b(error|failed|failure|invalid|unable|wrong|declined|insufficient|try again|not found|denied|expired|incorrect|required|unavailable|timed out|could not|couldn.t|cannot|can.t)\b',
  caseSensitive: false,
);

Set<RenderObject> onstageObjects() {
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

bool tappable(Widget w) =>
    w is ButtonStyleButton ||
    w is IconButton ||
    w is FloatingActionButton ||
    w is CupertinoButton ||
    (w is ListTile && w.onTap != null) ||
    (w is InkWell && w.onTap != null) ||
    (w is GestureDetector && w.onTap != null);

String? tooltip(Widget w) => switch (w) {
  IconButton(:final tooltip) => tooltip,
  FloatingActionButton(:final tooltip) => tooltip,
  _ => null,
};

/// Widgets whose words are records, not interface: list and table rows and
/// the items of a built list or grid. They are counted, never read.
bool holdsRows(Widget w) =>
    w is ListTile ||
    w is DataTable ||
    w is Table ||
    (w is SliverMultiBoxAdaptorWidget &&
        w is! SliverFillViewport &&
        w.delegate is SliverChildBuilderDelegate);
