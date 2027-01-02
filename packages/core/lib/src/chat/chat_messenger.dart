part of 'chat_engine.dart';

extension FtEngageChatMessenger on FtEngageChat {
  bool get messengerPaused => _api.paused;

  Future<void> reopenMessenger() async {
    try {
      await _api.open(force: true);
    } on Object {
      return;
    }
    await refresh();
  }

  ChatApi get messengerApi => _api;
  Uri? get messengerLiveUrl => _live;
  SealPolicy get messengerSeal => _seal;
  KeyValueStore get messengerStore => _store;
  String? get messengerUserId => _api.userId;

  void _switch(ChatConversation? next) {
    _view++;
    _stopLive?.call();
    _stopLive = null;
    _set(
      _snap.copyWith(
        conversation: () => next,
        messages: next == null ? _pending : const [],
        hasOlder: false,
        agentTyping: () => null,
      ),
    );
  }

  Future<void> view(String conversationId) async {
    _focus = conversationId;
    _pinnedView = true;
    _fresh = false;
    if (_snap.conversation?.id == conversationId) {
      await refresh();
      return;
    }
    _switch(null);
    try {
      final (conv, msgs, _) = await _api.messages(conversationId);
      if (conv == null || _focus != conversationId) return;
      _switch(conv);
      _set(
        _snap.copyWith(
          status: 'ready',
          messages: mergeChatMessages(msgs, _pending),
          hasOlder: msgs.isNotEmpty && msgs.first.seq > 1,
        ),
      );
      if (_visible) {
        seen();
        await _goLive();
      }
    } on ChatPaused {
      _set(_snap.copyWith(status: 'paused'));
    } on Object {
      _set(_snap.copyWith(status: 'offline'));
    }
  }

  void openNewConversation() {
    _focus = null;
    _pinnedView = false;
    _fresh = true;
    _draft = 'new:${_clientId()}';
    _switch(null);
  }

  void leaveView() {
    _pinnedView = false;
    _fresh = false;
  }

  /// Puts the customer's reaction on a message, or takes it off with null. Shown at once and put back if refused.
  Future<bool> react(String messageId, String? emoji) async {
    final before = _snap.messages.where((m) => m.id == messageId).firstOrNull;
    if (before == null || before.pending || before.failed) return false;
    _replace(before.reacted(emoji));
    try {
      final j = await _api.call(
        emoji == null ? 'DELETE' : 'PUT',
        '/v1/chat/messages/${Uri.encodeComponent(messageId)}/reaction',
        emoji == null ? null : {'emoji': emoji},
      );
      final saved = j['message'];
      if (saved is Map) {
        _replace(ChatMessage.fromJson(saved.cast<String, dynamic>()));
      }
      return true;
    } on Object {
      _replace(before);
      return false;
    }
  }

  void _replace(ChatMessage next) {
    if (!_snap.messages.any((m) => m.id == next.id)) return;
    _set(
      _snap.copyWith(
        messages: [for (final m in _snap.messages) m.id == next.id ? next : m],
      ),
    );
  }

  Future<void> shareScreen({List<String> tools = const []}) async {
    final c = _snap.conversation;
    if (c == null || c.ended || _snap.screen == 'on') return;
    if (_snap.screen != 'asked') {
      try {
        await _api.call('POST', '/v1/chat/screen', {
          'conversationId': c.id,
          'action': 'offer',
        });
      } on Object {
        _set(_snap.copyWith(error: () => 'screen_offer_failed'));
        return;
      }
      _set(_snap.copyWith(screen: () => 'asked'));
    }
    await answerScreenShare(accept: true, tools: tools);
  }

  Future<void> viewingAgentScreen() async {
    final c = _snap.conversation;
    if (c == null) return;
    _set(_snap.copyWith(agentSharing: true));
    try {
      await _api.call('POST', '/v1/chat/screen', {
        'conversationId': c.id,
        'action': 'viewing',
      });
    } on Object {
      return;
    }
  }

  void _onMessengerScreen(String action, String data) {
    switch (action) {
      case 'offered':
        break;
      case 'highlight':
        final v = data.split(',').map(double.tryParse).toList();
        if (v.length == 4 && v.every((n) => n != null)) {
          _set(
            _snap.copyWith(
              highlight: () => (x: v[0]!, y: v[1]!, w: v[2]!, h: v[3]!),
            ),
          );
        }
      case 'clear':
        _set(_snap.copyWith(highlight: () => null, point: () => null));
      case 'agent_on':
        unawaited(viewingAgentScreen());
      case 'agent_frame':
        if (data.startsWith('data:image/')) {
          _set(_snap.copyWith(agentFrame: () => data, agentSharing: true));
        }
      case 'agent_off':
        _set(_snap.copyWith(agentFrame: () => null, agentSharing: false));
    }
  }
}
