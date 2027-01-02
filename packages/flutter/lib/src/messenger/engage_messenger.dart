import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import '../chat/chat_style.dart';
import '../chat/engage_screen_share.dart';
import '../insights/own_screens.dart';
import 'colors.dart';
import 'call_start.dart';
import 'floating_call.dart';
import 'help_source.dart';
import 'host.dart';
import 'layout.dart';
import 'live_call.dart';
import 'new_chat.dart';
import 'options.dart';
import 'served_help.dart';
import 'tour_overlay.dart';
import 'tour_steps.dart';
import 'views.dart';

part 'messenger_actions.dart';

class EngageMessenger extends StatefulWidget {
  const EngageMessenger({
    super.key,
    required this.chat,
    this.options = const EngageMessengerOptions(),
    this.data,
  });

  final FtEngageChat chat;
  final EngageMessengerOptions options;
  final EngageMessengerData? data;

  static Future<void> open(
    BuildContext context,
    FtEngageChat chat, {
    CallAudioFactory? calls,
    EngageHelpSource? help,
    List<EngageTopic> topics = const [],
    void Function(InboxMessage message, String? link)? onOpenUpdate,
    String? fontFamily,
    MessengerTab? tab,
  }) {
    final options = EngageMessengerOptions(
      calls: calls,
      help: help,
      topics: topics,
      onOpenUpdate: onOpenUpdate,
      fontFamily: fontFamily,
      tab: tab,
    );
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => EngageMessenger(chat: chat, options: options),
      ),
    );
  }

  @override
  State<EngageMessenger> createState() => _EngageMessengerState();
}

class _EngageMessengerState extends State<EngageMessenger>
    with WidgetsBindingObserver, _Actions {
  StreamSubscription<MessengerSnapshot>? _dataSub;
  StreamSubscription<ChatSnapshot>? _chatSub;
  OverlayState? _overlay;
  NavigatorState? _navigator;

  @override
  void initState() {
    super.initState();
    final live = LiveCall.current.value;
    final reused = live != null && live.data.chat == widget.chat;
    data =
        widget.data ?? (reused ? live.data : EngageMessengerData(widget.chat));
    if (reused) live.released = false;
    snapshot = data.snapshot;
    chatSnapshot = chat.snapshot;
    tab = widget.options.tab;
    _dataSub = data.changes.listen(_onData);
    _chatSub = chat.changes.listen((s) => setState(() => chatSnapshot = s));
    LiveCall.current.addListener(_onLive);
    WidgetsBinding.instance.addObserver(this);
    if (!reused) unawaited(data.start());
  }

  void _onLive() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _overlay = Overlay.maybeOf(context, rootOverlay: true);
    _navigator = Navigator.maybeOf(context, rootNavigator: true);
  }

  void _onData(MessengerSnapshot next) {
    final first = snapshot.status == 'loading' && next.status != 'loading';
    if (next.status == 'signin' && snapshot.status != 'signin') {
      debugPrint(
        'FT.Engage refused this customer\'s chats. With "protect chat" on, '
        'pass userId and userHash to engage.chat().',
      );
    }
    setState(() => snapshot = next);
    _ringing(next);
    if (first) {
      _load(current);
      unawaited(_offerTour());
    }
  }

  Future<void> _offerTour() async {
    if (await data.tourDue() && mounted) replayTour();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(data.reload());
      if (detail is ChatDetail) chat.show();
    } else if (state == AppLifecycleState.paused) {
      chat.hide();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    LiveCall.current.removeListener(_onLive);
    _dataSub?.cancel();
    _chatSub?.cancel();
    chat.leaveView();
    final live = LiveCall.current.value;
    final overlay = _overlay;
    final navigator = _navigator;
    if (live != null && live.data == data && !live.incoming) {
      live.released = true;
      final again = widget;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (overlay == null || !overlay.mounted) return;
        showFloatingCall(overlay, live, () {
          navigator?.push(
            MaterialPageRoute<void>(
              fullscreenDialog: true,
              builder: (_) =>
                  EngageMessenger(chat: again.chat, options: again.options),
            ),
          );
        });
      });
    } else {
      live?.gone();
      if (widget.data == null) unawaited(data.dispose());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = withChatFont(
      context,
      Builder(builder: _page),
      family: widget.options.fontFamily,
    );
    return ConversationContent(
      child: EngageScreenShare.wraps(context)
          ? page
          : EngageScreenShare(chat: chat, child: page),
    );
  }

  Widget _page(BuildContext context) {
    colors = MessengerColors.of(
      snapshot.theme.accent == null ? chatSnapshot.theme : snapshot.theme,
      Theme.of(context),
    );
    wide = MediaQuery.sizeOf(context).width >= 720;
    return PopScope(
      canPop: wide || detail == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) {
          select(detail is TicketDetail ? const TicketsDetail() : null);
        }
      },
      child: Scaffold(
        backgroundColor: colors.bg,
        body: Stack(
          children: [
            Positioned.fill(
              child: MessengerLayout(host: this, tab: current, detail: detail),
            ),
            if (touring != null)
              Positioned.fill(
                child: TourOverlay(
                  host: this,
                  steps: touring!,
                  onStep: _tourStep,
                  onDone: _tourDone,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
