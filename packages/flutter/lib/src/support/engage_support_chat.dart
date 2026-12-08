import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

/// A ready-made support chat. The AI agent answers first; "Talk to a person" hands the chat to the app's team,
/// and their replies appear live while this screen is open (the live socket closes when it is left).
class EngageSupportChat extends StatefulWidget {
  const EngageSupportChat({
    super.key,
    required this.client,
    this.name,
    this.email,
    this.title = 'Support',
  });

  /// Usually `engage.client`.
  final EngageClient client;
  final String? name;
  final String? email;
  final String title;

  @override
  State<EngageSupportChat> createState() => _EngageSupportChatState();
}

class _EngageSupportChatState extends State<EngageSupportChat> {
  final _text = TextEditingController();
  SupportChat? _chat;
  StreamSubscription<SupportChat?>? _live;
  bool _sending = false;
  String? _note;

  @override
  void initState() {
    super.initState();
    widget.client.supportChat().then((c) {
      if (mounted && c != null) setState(() => _chat = c);
    });
    _live = widget.client.watchSupportChat().listen((c) {
      if (mounted && c != null) setState(() => _chat = c);
    });
  }

  @override
  void dispose() {
    _live?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    final next = await widget.client.sendSupportMessage(
      body,
      name: widget.name,
      email: widget.email,
      current: _chat,
    );
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (next != null) {
        _chat = next;
        _text.clear();
        _note = null;
      } else {
        _note = 'Could not send. Check your connection and try again.';
      }
    });
  }

  Future<void> _person() async {
    final r = await widget.client.talkToPerson();
    if (!mounted) return;
    setState(() {
      _note = switch (r) {
        Handoff.connecting => 'Connecting you to a person from the team.',
        Handoff.teamUnavailable =>
          'The team cannot take new chats right now. Leave your question and they will follow up.',
        Handoff.failed => 'Could not reach the team. Try again in a moment.',
      };
      if (r == Handoff.connecting && _chat != null) {
        _chat = SupportChat(
          id: _chat!.id,
          status: 'queued',
          messages: _chat!.messages,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final chat = _chat;
    final messages = chat?.messages ?? const <SupportChatMessage>[];
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          if (chat == null || chat.status == 'bot' || chat.status == 'none')
            TextButton(
              key: const Key('engage-talk-to-person'),
              onPressed: chat?.id == null ? null : _person,
              child: const Text('Talk to a person'),
            ),
        ],
      ),
      body: Column(
        children: [
          if (chat != null && (chat.withPerson || chat.waitingForPerson))
            Material(
              color: scheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Text(
                  chat.withPerson
                      ? 'You are chatting with the team.'
                      : 'Waiting for a person from the team.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          Expanded(
            child: ListView(
              reverse: true,
              padding: const EdgeInsets.all(12),
              children: [
                for (final m in messages.reversed) _Bubble(message: m),
              ],
            ),
          ),
          if (_note != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(_note!, key: const Key('engage-chat-note')),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('engage-chat-input'),
                      controller: _text,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 4000,
                      decoration: const InputDecoration(
                        hintText: 'Write a message',
                        counterText: '',
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  IconButton(
                    key: const Key('engage-chat-send'),
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message});

  final SupportChatMessage message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final m = message;
    if (m.author == 'system') {
      return Padding(
        padding: const EdgeInsets.all(6),
        child: Text(
          m.body,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
    }
    return Align(
      alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 320),
        decoration: BoxDecoration(
          color: m.mine
              ? scheme.primaryContainer
              : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!m.mine)
              Text(
                m.author == 'bot' ? 'Assistant' : 'Team',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            Text(m.body),
          ],
        ),
      ),
    );
  }
}
