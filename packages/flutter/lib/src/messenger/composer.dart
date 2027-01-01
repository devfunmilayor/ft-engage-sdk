import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:image_picker/image_picker.dart';

import '../chat/chat_conduct.dart';
import 'composer_field.dart';
import 'composer_menu.dart';
import 'composer_notice.dart';
import 'draft_files.dart';
import 'host.dart';
import 'voice_draft.dart';

class Composer extends StatefulWidget {
  const Composer({
    super.key,
    required this.host,
    required this.replyTo,
    required this.onReplyDone,
  });

  final MessengerHost host;
  final ChatMessage? replyTo;
  final VoidCallback onReplyDone;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  final text = TextEditingController();
  final focus = FocusNode();
  final voice = VoiceDraft();
  final files = <DraftFile>[];
  bool emoji = false;

  MessengerHost get host => widget.host;

  @override
  void initState() {
    super.initState();
    text.addListener(_changed);
    focus.addListener(_changed);
    voice.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    text.dispose();
    focus.dispose();
    voice.dispose();
    super.dispose();
  }

  Future<void> send() async {
    final reply = widget.replyTo?.id;
    if (voice.active) {
      await voice.send(host.chat, replyTo: reply);
      widget.onReplyDone();
      return;
    }
    final body = text.text.trim();
    if (body.isEmpty && files.isEmpty) return;
    unawaited(HapticFeedback.lightImpact());
    if (files.isEmpty) {
      host.chat.send(body, replyTo: reply);
    } else {
      for (var i = 0; i < files.length; i++) {
        final f = files[i];
        host.chat.sendMedia(
          f.kind,
          f.bytes,
          f.mime,
          extra: f.extra,
          caption: i == 0 ? body : '',
          replyTo: i == 0 ? reply : null,
        );
      }
    }
    setState(() {
      files.clear();
      emoji = false;
    });
    text.clear();
    widget.onReplyDone();
  }

  Future<void> photo(ImageSource source) async {
    final f = await pickPhoto(source);
    if (f != null && mounted) setState(() => files.add(f));
  }

  Future<void> document() async {
    final (f, problem) = await pickDocument();
    if (!mounted) return;
    if (problem != null) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(problem)));
    }
    if (f != null) setState(() => files.add(f));
  }

  void insert(String value) {
    final at = text.selection.isValid ? text.selection.start : text.text.length;
    final end = text.selection.isValid ? text.selection.end : at;
    text.value = TextEditingValue(
      text: text.text.replaceRange(at, end, value),
      selection: TextSelection.collapsed(offset: at + value.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = host.chatSnapshot;
    final conv = s.conversation;
    if (s.status == 'paused' || s.status == 'off') {
      return ComposerNotice(
        host: host,
        icon: Icons.info_outline_rounded,
        text: chatSessionRefused(s.error ?? '')
            ? 'We could not confirm your account, so this message cannot be sent.'
            : 'Chat is paused. Your history is safe.',
      );
    }
    final here = host.snapshot.history
        ?.where((h) => h.id == conv?.id)
        .firstOrNull;
    if (!host.snapshot.features.chats) {
      return ComposerNotice(
        host: host,
        icon: Icons.info_outline_rounded,
        text: 'New messages are switched off.',
      );
    }
    if (conv != null && !conv.ended && here?.canReply == false) {
      return ComposerNotice(
        host: host,
        icon: Icons.lock_outline_rounded,
        text: 'You can read this chat here, but not reply.',
      );
    }
    if (conv != null && conv.ended) {
      return ComposerNotice(
        host: host,
        icon: Icons.lock_outline_rounded,
        text: 'This chat has ended.',
        action: 'Reopen chat',
        onAction: host.chat.startNewChat,
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (s.conduct != null)
          ConductNotice(conduct: s.conduct!, onClose: host.chat.dismissConduct),
        ComposerField(
          key: host.anchor('composer'),
          host: host,
          text: text,
          focus: focus,
          voice: voice,
          files: files,
          emoji: emoji,
          replyTo: widget.replyTo,
          onReplyDone: widget.onReplyDone,
          onRemove: (f) => setState(() => files.remove(f)),
          onAttach: () =>
              showAttach(context, host, onPhoto: photo, onDocument: document),
          onCamera: () => photo(ImageSource.camera),
          onEmoji: () => setState(() => emoji = !emoji),
          onPick: insert,
          onSend: send,
        ),
      ],
    );
  }
}
