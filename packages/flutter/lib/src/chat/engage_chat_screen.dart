import 'engage_screen_share.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'chat_bits.dart';
import 'chat_bubble.dart';
import 'chat_capture.dart';
import 'chat_composer.dart';
import 'chat_conduct.dart';
import 'chat_popup.dart';
import 'chat_rating.dart';
import 'chat_style.dart';
import 'chat_text.dart';
import 'previous_chats.dart';

int _showing = 0;

/// The ready-made chat screen: push it with [EngageChatScreen.open]. Everything the customer needs is here: replies,
/// photos, voice notes, read ticks, typing, offline sending, locked endings and an animated rating.
class EngageChatScreen extends StatefulWidget {
  const EngageChatScreen({
    super.key,
    required this.chat,
    this.emojiBase,
    this.onCall,
    this.fontFamily,
  });

  final FtEngageChat chat;

  /// The typeface of the chat. FT.Engage's Outfit, bundled with the package, unless you give your own.
  final String? fontFamily;

  /// Where the animated rating emoji come from; your own copy of Noto Animated Emoji, for example.
  final String? emojiBase;

  /// Adds a Call button to the header. Give it a function that opens the call screen from ft_engage_calls, for
  /// example `(context) => showSupportCall(context, engage.client)`. Every call with the team is recorded.
  final Future<void> Function(BuildContext context)? onCall;

  /// Whether a chat screen is on the navigator now.
  static bool get isShowing => _showing > 0;

  /// Opens the chat for a tapped notification, including one that launched the
  /// app: waits for the navigator, for [ready] (say, your splash screen having
  /// moved on) and for the chat, then opens it once, on the chat the
  /// notification is about.
  static Future<bool> openFromPush(
    GlobalKey<NavigatorState> navigator, {
    required Future<FtEngageChat?> Function() chat,
    String? conversationId,
    bool Function()? ready,
    Future<void> Function(BuildContext context)? onCall,
    String? fontFamily,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    const step = Duration(milliseconds: 100);
    for (var waited = Duration.zero; waited < timeout; waited += step) {
      if (navigator.currentContext != null && (ready?.call() ?? true)) break;
      await Future<void>.delayed(step);
    }
    final found = await chat();
    final context = navigator.currentContext;
    if (found == null || context == null || !context.mounted) return false;
    if (conversationId != null) unawaited(found.focus(conversationId));
    if (!isShowing) {
      unawaited(open(context, found, onCall: onCall, fontFamily: fontFamily));
    }
    return true;
  }

  static Future<void> open(
    BuildContext context,
    FtEngageChat chat, {
    Future<void> Function(BuildContext context)? onCall,
    String? fontFamily,
  }) => Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: const Color(0x66000000),
      transitionDuration: const Duration(milliseconds: 460),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, _, _) => ChatPopup(
        child: EngageChatScreen(
          chat: chat,
          onCall: onCall,
          fontFamily: fontFamily,
        ),
      ),
      transitionsBuilder: (_, a, _, child) {
        final rise = CurvedAnimation(
          parent: a,
          curve: const Cubic(0.18, 1.0, 0.3, 1.04),
          reverseCurve: Curves.easeInCubic,
        );
        final fade = CurvedAnimation(
          parent: a,
          curve: const Interval(0, 0.6, curve: Curves.easeOut),
          reverseCurve: Curves.easeIn,
        );
        return FadeTransition(
          opacity: fade,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.1),
              end: Offset.zero,
            ).animate(rise),
            child: ScaleTransition(
              scale: Tween(begin: 0.94, end: 1.0).animate(rise),
              alignment: Alignment.bottomCenter,
              child: child,
            ),
          ),
        );
      },
    ),
  );

  @override
  State<EngageChatScreen> createState() => _EngageChatScreenState();
}

class _EngageChatScreenState extends State<EngageChatScreen>
    with WidgetsBindingObserver {
  late final ChatCapture _capture = ChatCapture(
    (event) => widget.chat.captured(event),
  );
  final _scroll = ScrollController();
  final _keys = <String, GlobalKey>{};
  StreamSubscription<ChatSnapshot>? _sub;
  ChatSnapshot _snap = const ChatSnapshot();
  ChatMessage? _reply;
  String? _flash;
  final _asked = <String>{};
  bool _wasOffline = false;
  bool _backOnline = false;

  @override
  void initState() {
    super.initState();
    _snap = widget.chat.snapshot;
    _sub = widget.chat.changes.listen(_on);
    widget.chat.show();
    _showing += 1;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_capture.start(block: _snap.blockScreenshots));
    _scroll.addListener(() {
      if (_scroll.position.maxScrollExtent - _scroll.position.pixels < 200) {
        widget.chat.loadOlder();
      }
      if (_scroll.position.pixels < 60) widget.chat.seen();
    });
  }

  void _on(ChatSnapshot s) {
    final offlineNow = s.status == 'offline';
    if (_wasOffline && s.status == 'ready') {
      _backOnline = true;
      Timer(
        const Duration(seconds: 2),
        () => mounted ? setState(() => _backOnline = false) : null,
      );
    }
    _wasOffline = offlineNow;
    setState(() => _snap = s);
    final c = s.conversation;
    if (c != null && c.ended && c.rating == null && !_asked.contains(c.id)) {
      _asked.add(c.id);
      WidgetsBinding.instance.addPostFrameCallback((_) => _rate(s));
    }
    if (_scroll.hasClients && _scroll.position.pixels < 60) widget.chat.seen();
  }

  void _rate(ChatSnapshot s) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => RatingSheet(
      colors: _colors,
      onRate: (r, comment) =>
          widget.chat.rate(r, comment: comment.isEmpty ? null : comment),
      emojiBase:
          widget.emojiBase ?? 'https://fonts.gstatic.com/s/e/notoemoji/latest',
    ),
  );

  ChatColors get _colors => ChatColors.of(
    _snap.theme,
    Theme.of(context).brightness == Brightness.dark,
  );

  void _jump(String id) {
    final ctx = _keys[id]?.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      alignment: 0.4,
    );
    setState(() => _flash = id);
    Timer(
      const Duration(milliseconds: 1300),
      () => mounted ? setState(() => _flash = null) : null,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        widget.chat.show();
      case AppLifecycleState.paused || AppLifecycleState.hidden:
        widget.chat.hide();
      case AppLifecycleState.inactive || AppLifecycleState.detached:
        break;
    }
  }

  @override
  void dispose() {
    _showing -= 1;
    WidgetsBinding.instance.removeObserver(this);
    _sub?.cancel();
    widget.chat.hide();
    unawaited(_capture.stop());
    _scroll.dispose();
    super.dispose();
  }

  String get _status {
    final c = _snap.conversation;
    if (_snap.agentTyping != null) return '${_snap.agentTyping} is typing…';
    return switch (c?.state) {
      'agent' => 'Online',
      'queued' => 'Connecting you to a person',
      'ended' => 'Chat ended',
      'bot' => 'AI assistant',
      _ => 'We usually reply in a few minutes',
    };
  }

  String get _teamName => _snap.theme.teamName ?? 'Support';

  /// In a chat with a person, the header is that person; otherwise it is the team.
  String get _headerName {
    final c = _snap.conversation;
    return c?.state == 'agent' ? (c?.agentName ?? _teamName) : _teamName;
  }

  String? get _headerPhoto {
    final c = _snap.conversation;
    return c?.state == 'agent' && c?.agentAvatarUrl != null
        ? c!.agentAvatarUrl
        : _snap.theme.avatarUrl;
  }

  List<Widget> _items(ChatColors c) {
    final list = _snap.messages;
    final out = <Widget>[];
    for (var i = 0; i < list.length; i++) {
      final m = list[i];
      final prev = i > 0 ? list[i - 1] : null;
      if (prev == null || prev.at.toLocal().day != m.at.toLocal().day) {
        out.add(
          ChatChip(
            text: MaterialLocalizations.of(
              context,
            ).formatMediumDate(m.at.toLocal()),
            colors: c,
          ),
        );
      }
      final first =
          prev == null ||
          prev.author != m.author ||
          prev.isSystem ||
          m.at.difference(prev.at).inMinutes > 3;
      final key = _keys.putIfAbsent(
        m.pending ? 'c:${m.clientId}' : m.id,
        GlobalKey.new,
      );
      out.add(
        KeyedSubtree(
          key: key,
          child: m.isSystem
              ? ChatChip(
                  text: systemText(m),
                  colors: c,
                  avatarUrl: m.meta?.event == 'joined'
                      ? m.meta?.avatarUrl
                      : null,
                  warn:
                      m.meta?.event == 'screenshot' ||
                      m.meta?.event == 'recording_started',
                )
              : TweenAnimationBuilder<double>(
                  key: ValueKey(m.pending ? 'c:${m.clientId}' : m.id),
                  tween: Tween(
                    begin: DateTime.now().difference(m.at).inSeconds < 4
                        ? 0
                        : 1,
                    end: 1,
                  ),
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutBack,
                  builder: (_, t, child) => Opacity(
                    opacity: t.clamp(0, 1),
                    child: Transform.translate(
                      offset: Offset(0, 12 * (1 - t)),
                      child: child,
                    ),
                  ),
                  child: ChatBubble(
                    message: m,
                    first: first,
                    snapshot: _snap,
                    chat: widget.chat,
                    colors: c,
                    highlight: _flash == m.id,
                    onJump: _jump,
                    onReply: (m) => setState(() => _reply = m),
                  ),
                ),
        ),
      );
    }
    if (_snap.agentTyping != null) {
      out.add(
        Align(
          alignment: Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: c.line),
            ),
            child: TypingDots(color: c.faint),
          ),
        ),
      );
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final page = withChatFont(
      context,
      _scaffold(context),
      family: widget.fontFamily,
    );
    if (context.findAncestorWidgetOfExactType<EngageScreenShare>() != null) {
      return page;
    }
    return EngageScreenShare(chat: widget.chat, child: page);
  }

  Widget _scaffold(BuildContext context) {
    final c = _colors;
    final conv = _snap.conversation;
    final items = _items(c).reversed.toList();
    return Scaffold(
      backgroundColor: c.bg,
      appBar: AppBar(
        backgroundColor: c.header,
        foregroundColor: c.onHeader,
        titleSpacing: 0,
        title: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                CircleAvatar(
                  key: const Key('chat-header-avatar'),
                  radius: 18,
                  backgroundColor: c.onHeader.withValues(alpha: 0.18),
                  foregroundImage: _headerPhoto == null
                      ? null
                      : NetworkImage(_headerPhoto!),
                  child: Text(
                    _headerName.isEmpty ? '?' : _headerName[0].toUpperCase(),
                    style: TextStyle(color: c.onHeader),
                  ),
                ),
                if (conv?.state == 'agent')
                  Positioned(
                    right: -1,
                    bottom: -1,
                    child: Container(
                      width: 11,
                      height: 11,
                      decoration: BoxDecoration(
                        color: const Color(0xFF22C55E),
                        shape: BoxShape.circle,
                        border: Border.all(color: c.header, width: 2),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _headerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    child: Row(
                      key: ValueKey(_status),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (conv?.state == 'bot' && _snap.agentTyping == null)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Icon(
                              Icons.auto_awesome,
                              key: const Key('chat-ai-badge'),
                              size: 13,
                              color: c.onHeader.withValues(alpha: 0.85),
                            ),
                          ),
                        Flexible(
                          child: Text(
                            _status,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: c.onHeader.withValues(alpha: 0.8),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          if (widget.onCall != null && !(conv?.ended ?? false))
            IconButton(
              key: const Key('chat-call'),
              tooltip: 'Call support (recorded)',
              onPressed: () => widget.onCall!(context),
              icon: const Icon(Icons.call_rounded),
            ),
          if (conv != null && !conv.ended && conv.state != 'agent')
            IconButton(
              tooltip: 'Talk to a person',
              onPressed: widget.chat.talkToPerson,
              icon: const Icon(Icons.support_agent_rounded),
            ),
          PopupMenuButton<String>(
            key: const Key('chat-menu'),
            onSelected: (v) => switch (v) {
              'end' => widget.chat.end(),
              'previous' => showPreviousChats(
                context,
                widget.chat,
                _colors,
                fontFamily: widget.fontFamily,
              ),
              _ => widget.chat.setNotifications(!_snap.notify),
            },
            itemBuilder: (_) => [
              CheckedPopupMenuItem(
                key: const Key('chat-notifications'),
                value: 'notify',
                checked: _snap.notify,
                child: const Text('Chat notifications'),
              ),
              if (_snap.earlier.isNotEmpty)
                const PopupMenuItem(
                  key: Key('chat-previous'),
                  value: 'previous',
                  child: Text('Previous chats'),
                ),
              if (conv != null && !conv.ended)
                const PopupMenuItem(value: 'end', child: Text('End chat')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            child: _snap.status == 'offline' || _backOnline
                ? Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    color: _backOnline
                        ? const Color(0xFFDFF6E9)
                        : const Color(0xFFFFF4D6),
                    child: Text(
                      _backOnline
                          ? 'Back online'
                          : "You're offline. Messages will send when you're back.",
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: _backOnline
                            ? const Color(0xFF0D5B35)
                            : const Color(0xFF6B4E00),
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Text(
                        _snap.theme.greeting,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: c.ink,
                        ),
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                    itemCount: items.length,
                    itemBuilder: (_, i) => items[i],
                  ),
          ),
          if (_snap.status == 'paused' || _snap.status == 'off')
            Padding(
              padding: const EdgeInsets.all(18),
              child: Text(
                'Chat is unavailable right now. Please try again later.',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.muted),
              ),
            )
          else if (conv != null && conv.ended)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.lock_rounded, size: 16, color: c.muted),
                        const SizedBox(width: 6),
                        Text(
                          'This chat has ended.',
                          style: TextStyle(color: c.muted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: c.ink,
                        foregroundColor: c.bg,
                      ),
                      onPressed: widget.chat.startNewChat,
                      child: const Text('Start a new chat'),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            AnimatedSize(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              alignment: Alignment.bottomCenter,
              child: _snap.conduct == null
                  ? const SizedBox(width: double.infinity)
                  : ConductNotice(
                      conduct: _snap.conduct!,
                      onClose: widget.chat.dismissConduct,
                    ),
            ),
            ChatComposer(
              chat: widget.chat,
              colors: c,
              replyTo: _reply,
              onReplyDone: () => setState(() => _reply = null),
            ),
          ],
        ],
      ),
    );
  }
}
