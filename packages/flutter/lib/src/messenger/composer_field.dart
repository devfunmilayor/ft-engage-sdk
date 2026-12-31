import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import '../chat/chat_text.dart';
import 'composer_tray.dart';
import 'composer_voice.dart';
import 'draft_files.dart';
import 'emoji_panel.dart';
import 'host.dart';
import 'voice_draft.dart';

class ComposerField extends StatelessWidget {
  const ComposerField({
    super.key,
    required this.host,
    required this.text,
    required this.focus,
    required this.voice,
    required this.files,
    required this.emoji,
    required this.replyTo,
    required this.onReplyDone,
    required this.onRemove,
    required this.onAttach,
    required this.onCamera,
    required this.onEmoji,
    required this.onPick,
    required this.onSend,
  });

  final MessengerHost host;
  final TextEditingController text;
  final FocusNode focus;
  final VoiceDraft voice;
  final List<DraftFile> files;
  final bool emoji;
  final ChatMessage? replyTo;
  final VoidCallback onReplyDone;
  final ValueChanged<DraftFile> onRemove;
  final VoidCallback onAttach;
  final VoidCallback onCamera;
  final VoidCallback onEmoji;
  final ValueChanged<String> onPick;
  final VoidCallback onSend;

  Widget _action(String tip, IconData icon, VoidCallback onTap) => IconButton(
    tooltip: tip,
    constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
    onPressed: onTap,
    icon: Icon(icon, size: 21, color: host.colors.muted),
  );

  @override
  Widget build(BuildContext context) {
    final c = host.colors;
    final f = host.snapshot.features;
    final offline = host.chatSnapshot.status == 'offline';
    final ready =
        text.text.trim().isNotEmpty || files.isNotEmpty || voice.active;
    return Container(
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(top: BorderSide(color: c.line)),
      ),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (offline)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'No network. Your message waits here and sends when you '
                  'are back.',
                  style: TextStyle(fontSize: 12.5, color: c.amber),
                ),
              ),
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: focus.hasFocus ? c.accent : c.line),
              ),
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (replyTo != null)
                    ReplyPreview(
                      colors: c,
                      name: authorOf(replyTo!),
                      line: previewOf(replyTo!),
                      onClose: onReplyDone,
                    ),
                  if (files.isNotEmpty)
                    FileTray(colors: c, files: files, onRemove: onRemove),
                  if (voice.active)
                    VoiceBar(colors: c, voice: voice, onSend: onSend)
                  else ...[
                    TextField(
                      controller: text,
                      focusNode: focus,
                      minLines: 1,
                      maxLines: 6,
                      maxLength: 4000,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) => host.chat.typing(),
                      style: TextStyle(fontSize: 16, color: c.ink),
                      cursorColor: c.accent,
                      decoration: InputDecoration(
                        hintText: files.isEmpty
                            ? 'Write a message'
                            : 'Add a caption',
                        hintStyle: TextStyle(color: c.muted),
                        counterText: '',
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.fromLTRB(
                          10,
                          10,
                          10,
                          6,
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        if (f.attachments) ...[
                          _action(
                            'Attach',
                            Icons.attach_file_rounded,
                            onAttach,
                          ),
                          if (!kIsWeb)
                            _action(
                              'Camera',
                              Icons.photo_camera_outlined,
                              onCamera,
                            ),
                        ],
                        _action(
                          'Emoji',
                          Icons.sentiment_satisfied_alt_outlined,
                          onEmoji,
                        ),
                        const Spacer(),
                        if (f.voiceNotes && !kIsWeb)
                          _action(
                            'Record a voice note',
                            Icons.mic_none_rounded,
                            voice.start,
                          ),
                        IconButton.filled(
                          tooltip: 'Send',
                          style: IconButton.styleFrom(
                            backgroundColor: c.accent,
                            foregroundColor: c.onAccent,
                            disabledBackgroundColor: c.alt,
                            disabledForegroundColor: c.muted,
                            minimumSize: const Size(44, 44),
                          ),
                          onPressed: ready ? onSend : null,
                          icon: const Icon(Icons.send_outlined, size: 20),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            if (emoji) EmojiPanel(onPick: onPick),
          ],
        ),
      ),
    );
  }
}
