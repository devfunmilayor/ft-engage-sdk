import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Walks only what is painted: not a covered route, a tab that is not shown,
/// an offstage or fully transparent subtree, or a list row kept alive off
/// screen. Masking those would put boxes over the screen above them.
class PaintedWalk {
  PaintedWalk([Element? elements]) {
    if (elements != null) _index(elements);
  }

  final Set<RenderObject> _overlays = {};
  final Set<RenderObject> _unpainted = {};

  void _index(Element element) {
    final widget = element.widget;
    if (widget is Visibility && !widget.visible) {
      final box = element.renderObject;
      if (box != null) _unpainted.add(box);
    }
    if (widget is Overlay) {
      void theater(Element child) {
        if (child is RenderObjectElement) {
          _overlays.add(child.renderObject);
        } else {
          child.visitChildren(theater);
        }
      }

      element.visitChildren(theater);
    }
    element.visitChildren(_index);
  }

  void children(RenderObject object, void Function(RenderObject) visit) {
    if (_unpainted.contains(object)) return;
    if (object is RenderSliverOffstage && object.offstage) return;
    if (_overlays.contains(object) || object is RenderIndexedStack) {
      object.visitChildrenForSemantics(visit);
      return;
    }
    object.visitChildren((child) {
      if (object.paintsChild(child)) visit(child);
    });
  }

  /// What [object] lets [child] paint into, in the coordinates of [root].
  Rect? clip(RenderObject object, RenderObject child, RenderObject root) {
    if (object is! RenderBox || !object.hasSize) return null;
    var local = object.describeApproximatePaintClip(child);
    if (local == null) return null;
    if (object is RenderViewportBase) local = Offset.zero & object.size;
    return MatrixUtils.transformRect(
      object.getTransformTo(root),
      local,
    ).inflate(1);
  }
}
