import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:url_launcher/url_launcher.dart';

import 'chat_bits.dart';

/// Opens a document link outside the app. Replaceable in tests.
@visibleForTesting
Future<bool> Function(Uri url) openDocumentUrl = (url) =>
    launchUrl(url, mode: LaunchMode.externalApplication);

/// A document in the chat: a card with its type, name and size. Tap it to open it.
class ChatDocumentTile extends StatefulWidget {
  const ChatDocumentTile({
    super.key,
    required this.attachment,
    required this.chat,
    required this.colors,
    required this.mine,
  });

  final ChatAttachment attachment;
  final FtEngageChat chat;
  final ChatColors colors;
  final bool mine;

  @override
  State<ChatDocumentTile> createState() => _ChatDocumentTileState();
}

class _ChatDocumentTileState extends State<ChatDocumentTile> {
  var _busy = false;
  var _failed = false;

  Future<void> _open() async {
    final a = widget.attachment;
    if (_busy || a.key.isEmpty) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    var opened = false;
    try {
      final url = await widget.chat.mediaUrl(a.key);
      if (url != null) opened = await openDocumentUrl(Uri.parse(url));
    } on Object {
      opened = false;
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _failed = !opened;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final a = widget.attachment;
    final name = a.name ?? 'Document';
    final kind = chatDocumentKind(name);
    final ink = widget.mine ? c.onMine : c.ink;
    final soft = widget.mine ? c.onMine.withValues(alpha: 0.7) : c.muted;
    final (icon, tint) = switch (kind) {
      ChatDocumentKind.pdf => (Icons.picture_as_pdf_rounded, 0xFFE5484D),
      ChatDocumentKind.word => (Icons.description_rounded, 0xFF2B6CB0),
      ChatDocumentKind.sheet => (Icons.table_chart_rounded, 0xFF2F9E6B),
      ChatDocumentKind.slides => (Icons.slideshow_rounded, 0xFFE07B24),
      ChatDocumentKind.text => (Icons.article_rounded, 0xFF6B7280),
    };
    return Semantics(
      button: true,
      label: 'Open $name',
      child: InkWell(
        key: const Key('chat-document'),
        borderRadius: BorderRadius.circular(14),
        onTap: _open,
        child: Container(
          constraints: const BoxConstraints(minWidth: 200, maxWidth: 260),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: ink.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: Color(tint).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 21, color: Color(tint)),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                    ),
                    Text(
                      _failed
                          ? 'Could not open. Tap to try again'
                          : _busy
                          ? 'Opening'
                          : 'Tap to open',
                      style: TextStyle(fontSize: 11.5, color: soft),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(Icons.open_in_new_rounded, size: 17, color: soft),
            ],
          ),
        ),
      ),
    );
  }
}
