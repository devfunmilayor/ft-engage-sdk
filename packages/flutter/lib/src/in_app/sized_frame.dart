import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

/// The size the console chose for this screen, or null when the message has
/// none and is drawn as before. [slotWidth] is the room a slot gives it.
InAppFrameSize? frameSizeOf(
  BuildContext context,
  InAppDesign design, {
  double? slotWidth,
}) {
  if (design.size == null) return null;
  final media = MediaQuery.of(context);
  final inline = slotWidth != null;
  return resolveInAppSize(
    design.size,
    design.layout.name,
    InAppWindow(
      slotWidth ?? media.size.width,
      media.size.height,
      safeTop: inline ? 0 : media.padding.top,
      safeBottom: inline ? 0 : media.padding.bottom,
      safeLeft: inline ? 0 : media.padding.left,
      safeRight: inline ? 0 : media.padding.right,
      textScale: media.textScaler.scale(14) / 14,
    ),
  );
}

/// Holds [child] to the chosen size, never past the room there is.
class SizedMessage extends StatelessWidget {
  const SizedMessage({super.key, required this.size, required this.child});

  final InAppFrameSize size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final width = size.width?.toDouble();
    final height = size.height?.toDouble();
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: size.maxWidth.toDouble(),
        maxHeight: size.maxHeight.toDouble(),
      ),
      child: width == null && height == null
          ? child
          : SizedBox(width: width, height: height, child: child),
    );
  }
}

/// Tells picture blocks how the console asked them to be shown.
class PictureSizing extends InheritedWidget {
  const PictureSizing({super.key, this.size, required super.child});

  final InAppFrameSize? size;

  static InAppFrameSize? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PictureSizing>()?.size;

  @override
  bool updateShouldNotify(PictureSizing old) =>
      old.size?.fit != size?.fit || old.size?.aspect != size?.aspect;
}
