import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import '../chat/chat_bits.dart';

class MessengerColors {
  MessengerColors(this.theme, this.dark, this.fallback);

  factory MessengerColors.of(ChatTheme theme, ThemeData host) =>
      MessengerColors(
        theme,
        host.brightness == Brightness.dark,
        host.colorScheme.primary,
      );

  final ChatTheme theme;
  final bool dark;
  final Color fallback;

  ChatPalette? get _server => dark ? theme.dark : theme.light;

  Color get accent {
    final hex = _server?.accent ?? theme.accent;
    return hex == null ? fallback : ChatColors.parse(hex);
  }

  Color get onAccent {
    final hex = _server?.onAccent;
    if (hex != null) return ChatColors.parse(hex);
    return accent.computeLuminance() > 0.4
        ? const Color(0xFF13181B)
        : Colors.white;
  }

  Color get accentText => Color(
    ensureContrast(accent.toARGB32() & 0xFFFFFF, bg.toARGB32() & 0xFFFFFF, 4.5),
  );

  Color _pick(int light, int night) => Color(dark ? night : light);

  Color get bg => _pick(0xFFFFFFFF, 0xFF15181A);
  Color get alt => _pick(0xFFF3F5F6, 0xFF1D2124);
  Color get thread => _pick(0xFFF1F3F5, 0xFF101214);
  Color get line => _pick(0xFFE3E7E9, 0xFF2B3034);
  Color get ink => _pick(0xFF13181B, 0xFFEEF1F2);
  Color get muted => _pick(0xFF596268, 0xFFA3ADB3);
  Color get card => _pick(0xFFFFFFFF, 0xFF1F2326);
  Color get red => _pick(0xFFC8322B, 0xFFFF7A72);
  Color get amber => _pick(0xFF97600A, 0xFFF0B54B);
  Color get green => _pick(0xFF13803F, 0xFF4CD58A);
  Color get online => const Color(0xFF22A861);
  Color get mine =>
      Color.alphaBlend(accent.withValues(alpha: dark ? 0.34 : 0.15), bg);
  Color get soft =>
      Color.alphaBlend(accent.withValues(alpha: dark ? 0.24 : 0.11), bg);

  ChatColors get chat => ChatColors.of(theme, dark);
}
