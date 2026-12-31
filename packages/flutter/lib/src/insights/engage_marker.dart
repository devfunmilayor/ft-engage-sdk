import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

enum MarkerKind { target, sensitive, visible, secure, conversation }

class EngageTarget extends SingleChildRenderObjectWidget {
  const EngageTarget({
    super.key,
    required this.id,
    this.interactive = false,
    super.child,
  });

  final String id;
  final bool interactive;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderEngageMarker(MarkerKind.target, id, interactive);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderEngageMarker renderObject,
  ) {
    renderObject
      ..id = id
      ..interactive = interactive;
  }
}

class EngageSensitive extends SingleChildRenderObjectWidget {
  const EngageSensitive({super.key, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderEngageMarker(MarkerKind.sensitive, null, false);
}

/// Marks a custom PIN pad or other secret keyboard. Recordings cover it as a
/// whole and keep touches on it as the area only, never a key or a position.
class EngageSecureEntry extends SingleChildRenderObjectWidget {
  const EngageSecureEntry({super.key, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderEngageMarker(MarkerKind.secure, null, false);
}

/// Shows what is inside in recordings and screen pictures, for fields that
/// hold nothing personal, such as a country or language picker. Text inputs
/// are covered by default; inside this they are shown. Password and other
/// obscured fields, platform views, and any text that looks like personal data
/// (an email, a phone or card number) stay covered.
class EngageVisible extends SingleChildRenderObjectWidget {
  const EngageVisible({super.key, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderEngageMarker(MarkerKind.visible, null, false);
}

class RenderEngageMarker extends RenderProxyBox {
  RenderEngageMarker(this.kind, this.id, this.interactive);

  final MarkerKind kind;
  String? id;
  bool interactive;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final hit = super.hitTest(result, position: position);
    if (!hit && size.contains(position)) {
      result.add(BoxHitTestEntry(this, position));
    }
    return hit;
  }
}
