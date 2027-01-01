part of 'engage_messenger.dart';

mixin _Actions on State<EngageMessenger> implements MessengerHost {
  @override
  late final EngageMessengerData data;
  @override
  late MessengerSnapshot snapshot;
  @override
  late ChatSnapshot chatSnapshot;
  @override
  late MessengerColors colors;
  @override
  bool wide = false;
  final _anchors = <String, GlobalKey>{};
  MessengerTab? tab;
  MessengerDetail? detail;
  List<TourStep>? touring;

  @override
  FtEngageChat get chat => widget.chat;

  @override
  EngageMessengerOptions get options => widget.options;

  List<MessengerTab> get tabs =>
      visibleTabs(snapshot.features, help: helpSource != null);

  ServedHelp? _served;

  @override
  EngageHelpSource? get helpSource =>
      options.help ??
      (snapshot.features.help ? _served ??= ServedHelp(data.api) : null);

  MessengerTab get current {
    final wanted = tab ?? snapshot.features.first;
    return wanted != null && tabs.contains(wanted) ? wanted : tabs.first;
  }

  @override
  GlobalKey anchor(String name) => _anchors.putIfAbsent(name, GlobalKey.new);

  @override
  bool get canCall =>
      options.calls != null &&
      data.socket != null &&
      snapshot.features.calls &&
      snapshot.features.customerCalls &&
      snapshot.status != 'paused';

  void _load(MessengerTab t) {
    final f = snapshot.features;
    switch (t) {
      case MessengerTab.chats:
        if (f.history) unawaited(data.loadHistory());
      case MessengerTab.calls:
        if (!f.calls || !f.history) return;
        unawaited(data.loadCalls().then((_) => data.seeCalls()));
      case MessengerTab.updates:
        unawaited(data.loadInbox());
      case MessengerTab.help:
        break;
    }
  }

  @override
  void select(MessengerDetail? next) => setState(() => detail = next);

  @override
  void showTab(MessengerTab next) {
    setState(() {
      tab = next;
      detail = null;
    });
    _load(next);
  }

  @override
  Future<void> openChat(String conversationId) async {
    setState(() {
      tab = MessengerTab.chats;
      detail = const ChatDetail();
    });
    await chat.view(conversationId);
  }

  void _openNew([EngageTopic? topic]) {
    final open = snapshot.history
        ?.where((h) => !h.ended && h.thisDevice)
        .firstOrNull;
    if (open != null) {
      unawaited(openChat(open.id));
    } else {
      final c = chat.snapshot.conversation;
      if (c == null || c.ended) chat.openNewConversation();
      setState(() {
        tab = MessengerTab.chats;
        detail = const ChatDetail();
      });
    }
    if (topic != null) chat.send(topic.title);
  }

  /// The project's own topics, which place the chat they open in the right queue.
  void _openServed(ChatTopicChoice? topic) {
    _openNew();
    if (topic != null) chat.send(topic.title, topicId: topic.id);
  }

  @override
  void newChat() {
    if (options.topics.isEmpty && snapshot.features.topics.isEmpty) {
      return _openNew();
    }
    unawaited(showNewChat(context, this, _openNew, _openServed));
  }

  @override
  void callTeam([String? conversationId]) =>
      unawaited(placeCall(context, this, conversationId));

  @override
  void close() => unawaited(Navigator.of(context).maybePop());

  @override
  void replayTour() => setState(() {
    detail = null;
    touring = tourSteps(
      snapshot,
      help: helpSource != null,
      calls: canCall,
      topics: options.topics.isNotEmpty || snapshot.features.topics.isNotEmpty,
    );
  });

  void _tourStep(TourStep step) {
    if (!mounted) return;
    setState(() {
      if (step.tab != null) tab = step.tab;
      detail = step.inChat ? const ChatDetail() : null;
    });
  }

  void _tourDone(String status, int step) {
    setState(() {
      touring = null;
      detail = null;
    });
    unawaited(data.saveTour(status, step));
  }

  void _ringing(MessengerSnapshot s) {
    final call = s.call;
    final live = LiveCall.current.value;
    if (call == null || !call.incoming) {
      if (live != null && live.incoming) live.gone();
      return;
    }
    if (live != null) return;
    LiveCall.create(
      data,
      options.calls,
      name: call.agentName ?? s.theme.teamName ?? 'Support',
      avatarUrl: call.agentAvatarUrl,
      conversationId: call.conversationId,
      ringingId: call.id,
    );
  }
}
