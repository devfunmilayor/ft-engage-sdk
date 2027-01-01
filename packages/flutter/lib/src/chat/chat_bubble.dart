import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'chat_bits.dart';
import 'chat_document.dart';
import 'chat_style.dart';
import 'chat_media.dart';
import 'chat_text.dart';

class ChatBubble extends StatefulWidget {
  const ChatBubble({
    super.key,
    required this.message,
    required this.first,
    required this.snapshot,
    required this.chat,
    required this.colors,
    required this.onReply,
    this.onJump,
    this.highlight = false,
  });

  final ChatMessage message;
  final bool first;
  final ChatSnapshot snapshot;
  final FtEngageChat chat;
  final ChatColors colors;
  final ValueChanged<ChatMessage> onReply;
  final ValueChanged<String>? onJump;
  final bool highlight;

  @override
  State<ChatBubble> createState() => _ChatBubbleState();
}

class _ChatBubbleState extends State<ChatBubble>
    with SingleTickerProviderStateMixin {
  late final _drag = AnimationController.unbounded(vsync: this);
  bool _armed = false;

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  void _menu() {
    final m = widget.message;
    final open = !(widget.snapshot.conversation?.ended ?? false);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (open && !m.deleted)
              ListTile(
                leading: const Icon(Icons.reply_rounded),
                title: const Text('Reply'),
                onTap: () => {Navigator.pop(c), widget.onReply(m)},
              ),
            if (m.body.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('Copy'),
                onTap: () => {
                  Clipboard.setData(ClipboardData(text: m.body)),
                  Navigator.pop(c),
                },
              ),
            if (open &&
                m.mine &&
                !m.pending &&
                !m.failed &&
                !m.deleted &&
                DateTime.now().difference(m.at).inMinutes < 60)
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded),
                title: const Text('Delete for everyone'),
                onTap: () => {Navigator.pop(c), widget.chat.remove(m.id)},
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.message;
    final c = widget.colors;
    final s = widget.snapshot;
    final mine = m.mine;
    final quoted = s.byId(m.replyTo);
    final ended = s.conversation?.ended ?? false;
    final meta = mine ? c.onMine.withValues(alpha: 0.72) : c.faint;
    final fresh = m.pending || DateTime.now().difference(m.at).inSeconds < 8;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.first && !mine)
          Text(
            authorOf(m),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: c.link,
            ),
          ),
        if (quoted != null)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 6),
            child: QuoteBox(
              message: quoted,
              colors: c,
              onTap: () => widget.onJump?.call(quoted.id),
            ),
          ),
        if (m.deleted)
          Text(
            'This message was deleted',
            style: TextStyle(
              fontStyle: FontStyle.italic,
              color: mine ? c.onMine.withValues(alpha: 0.75) : c.faint,
            ),
          ),
        if (!m.deleted && m.kind == 'image' && m.attachment != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: ChatPicture(
              attachment: m.attachment!,
              chat: widget.chat,
              dataSaver: s.dataSaver,
            ),
          ),
        if (!m.deleted && m.kind == 'voice' && m.attachment != null)
          VoicePlayer(message: m, chat: widget.chat, colors: c),
        if (!m.deleted && m.kind == 'file' && m.attachment != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: ChatDocumentTile(
              attachment: m.attachment!,
              chat: widget.chat,
              colors: c,
              mine: mine,
            ),
          ),
        if (!m.deleted && m.body.isNotEmpty)
          Text(
            m.body,
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              color: mine ? c.onMine : c.ink,
            ),
          ),
        Align(
          alignment: Alignment.bottomRight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (m.masked) Icon(Icons.shield_outlined, size: 12, color: meta),
              const SizedBox(width: 3),
              Text(clockOf(m.at), style: TextStyle(fontSize: 10, color: meta)),
              if (m.pending && s.upload?.clientId == m.clientId) ...[
                const SizedBox(width: 3),
                Text(
                  'Uploading ${s.upload!.percent}%',
                  style: TextStyle(fontSize: 10, color: meta),
                ),
              ],
              if (mine) ...[
                const SizedBox(width: 3),
                Ticks(message: m, chat: s.conversation, colors: c),
              ],
            ],
          ),
        ),
      ],
    );
    final radius = BorderRadius.only(
      topLeft: Radius.circular(!mine && widget.first ? 6 : 20),
      topRight: Radius.circular(mine && widget.first ? 6 : 20),
      bottomLeft: const Radius.circular(20),
      bottomRight: const Radius.circular(20),
    );
    final bubble = AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      margin: EdgeInsets.only(top: widget.first ? 8 : 2),
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.8,
      ),
      padding: const EdgeInsets.fromLTRB(13, 8, 11, 6),
      decoration: BoxDecoration(
        color: widget.highlight
            ? const Color(0x66FDE68A)
            : mine
            ? c.mine
            : c.card,
        borderRadius: radius,
        border: mine ? null : Border.all(color: c.line, width: 0.8),
        boxShadow: const [
          BoxShadow(
            color: Color(0x08000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: body,
    );
    return GestureDetector(
      onLongPress: () {
        HapticFeedback.mediumImpact();
        _menu();
      },
      onHorizontalDragUpdate: ended || m.deleted
          ? null
          : (d) {
              _drag.value = (_drag.value + d.delta.dx).clamp(0, 72);
              final armed = _drag.value > 54;
              if (armed && !_armed) HapticFeedback.selectionClick();
              _armed = armed;
            },
      onHorizontalDragEnd: ended || m.deleted
          ? null
          : (_) {
              if (_armed) widget.onReply(m);
              _armed = false;
              _drag.animateWith(
                SpringSimulation(
                  const SpringDescription(mass: 1, stiffness: 420, damping: 26),
                  _drag.value,
                  0,
                  0,
                ),
              );
            },
      child: AnimatedBuilder(
        animation: _drag,
        builder: (context, child) => Stack(
          alignment: Alignment.centerLeft,
          children: [
            Opacity(
              opacity: (_drag.value / 72).clamp(0, 1),
              child: Icon(Icons.reply_rounded, color: c.muted),
            ),
            Transform.translate(offset: Offset(_drag.value, 0), child: child),
          ],
        ),
        child: Row(
          mainAxisAlignment: mine
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!mine && (m.author == 'agent' || m.author == 'bot'))
              Padding(
                padding: EdgeInsets.only(top: widget.first ? 8 : 0, right: 6),
                child: widget.first
                    ? ChatAvatar(
                        colors: c,
                        url: m.authorAvatarUrl,
                        name: m.authorName,
                        ai: m.author == 'bot',
                      )
                    : const SizedBox(width: 24),
              ),
            Flexible(
              child: fresh ? PopIn(fromRight: mine, child: bubble) : bubble,
            ),
          ],
        ),
      ),
    );
  }
}
