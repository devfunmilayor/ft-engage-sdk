import 'package:flutter/material.dart';

/// The chat's own typeface, FT.Engage's Outfit, bundled with the package. Give `fontFamily` to
/// [EngageChatScreen] to use your app's font instead.
const chatFontFamily = 'packages/ft_engage_flutter/Outfit';

/// Wraps the chat so every line of text uses [family] (Outfit by default) and the chat's calmer sizes.
Widget withChatFont(BuildContext context, Widget child, {String? family}) {
  final font = family ?? chatFontFamily;
  final base = Theme.of(context);
  return Theme(
    data: base.copyWith(
      textTheme: base.textTheme.apply(fontFamily: font),
      primaryTextTheme: base.primaryTextTheme.apply(fontFamily: font),
    ),
    child: DefaultTextStyle.merge(
      style: TextStyle(fontFamily: font),
      child: child,
    ),
  );
}

/// A message that settles in: it rises a few pixels, grows from 96 percent and fades up, once.
class PopIn extends StatelessWidget {
  const PopIn({super.key, required this.child, this.fromRight = false});

  final Widget child;
  final bool fromRight;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 280),
    curve: Curves.easeOutCubic,
    builder: (context, t, child) => Opacity(
      opacity: t,
      child: Transform.translate(
        offset: Offset(0, (1 - t) * 10),
        child: Transform.scale(
          scale: 0.96 + 0.04 * t,
          alignment: fromRight ? Alignment.bottomRight : Alignment.bottomLeft,
          child: child,
        ),
      ),
    ),
    child: child,
  );
}
