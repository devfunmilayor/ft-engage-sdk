part of 'messenger.dart';

extension MessengerSync on EngageMessengerData {
  String get _cacheKey => 'messenger.cache';

  Future<void> start() async {
    await _restore();
    await _loadPins();
    await chat.refresh();
    await loadState();
    await _pushTour();
    _listen();
  }

  void _listen() {
    _stopOverview?.call();
    _stopOverview = _socket?.subscribe(
      'subscription { chatOverview }',
      const {},
      (data) {
        final event = asMap(data['chatOverview']);
        if (event == null) return;
        overview([
          for (final a in event['changed'] as List? ?? const [])
            if (a is String) a,
        ]);
      },
    );
  }

  void overview(List<String> changed) {
    _dirty.addAll(changed);
    final shared = changed.every((a) => a == 'settings' || a == 'presence');
    _later?.cancel();
    _later = Timer(
      shared ? _jitter() : Duration.zero,
      () => unawaited(_apply()),
    );
  }

  Future<void> _apply() async {
    if (_disposed || _dirty.isEmpty) return;
    final areas = {..._dirty};
    _dirty.clear();
    if (areas.contains('settings') &&
        (chat.messengerPaused ||
            _snap.status == 'paused' ||
            _snap.status == 'off')) {
      await chat.reopenMessenger();
      _listen();
      areas.addAll(const ['chats', 'calls', 'inbox', 'tour']);
    }
    await loadState();
    final f = _snap.features;
    if (areas.contains('chats')) {
      if (f.history) await loadHistory();
      await chat.refresh();
    }
    if (areas.contains('calls') && f.calls && f.history) await loadCalls();
    if (areas.contains('inbox') && f.inbox) await loadInbox();
    if (areas.contains('tickets') && f.tickets) {
      _set(_snap.copyWith(ticketsChanged: _snap.ticketsChanged + 1));
      if (_snap.tickets != null) await loadTickets();
    }
    if (areas.contains('tour')) await _pushTour();
  }

  Future<void> reload() {
    overview(const [
      'chats',
      'calls',
      'inbox',
      'settings',
      'presence',
      'tour',
      'screen',
      'tickets',
    ]);
    return Future.value();
  }

  Future<void> _applyState(Map<String, dynamic> j) async {
    final theme = asMap(j['theme']);
    final features = asMap(j['features']);
    final badges = asMap(j['badges']);
    final team = asMap(j['team']);
    final call = asMap(j['call']);
    final screen = asMap(j['screen']);
    final paused = j['state'] == 'paused';
    _set(
      _snap.copyWith(
        status: paused ? 'paused' : 'ready',
        theme: theme == null ? null : ChatTheme.fromJson(theme),
        features: features == null
            ? null
            : MessengerFeatures.fromJson(features),
        badges: badges == null ? null : MessengerBadges.fromJson(badges),
        teamOnline: () =>
            team?['online'] is bool ? team!['online'] as bool : null,
        call: j.containsKey('call')
            ? () => call == null ? null : ActiveCall.fromJson(call)
            : null,
        agentShowing: asMap(screen?['agent']) != null,
      ),
    );
    _ageTeam();
    if (screen != null && asMap(screen['agent']) != null) {
      if (chat.snapshot.conversation?.id == screen['conversationId']) {
        await chat.viewingAgentScreen();
      }
    }
  }

  Future<void> _save() => chat.messengerStore.write(
    _cacheKey,
    jsonEncode({'owner': chat.messengerUserId, ..._cache}),
  );

  Future<void> _restore() async {
    final raw = await chat.messengerStore.read(_cacheKey);
    if (raw == null) return;
    final j = asMap(jsonDecode(raw));
    if (j == null || j['owner'] != chat.messengerUserId) return;
    final state = asMap(j['state']);
    if (state != null) {
      _cache['state'] = state;
      await _applyState(
        {...state}
          ..remove('call')
          ..remove('team'),
      );
    }
    final history = asMap(j['history']);
    final calls = asMap(j['calls']);
    final inbox = asMap(j['inbox']);
    _cache.addAll({'history': ?history, 'calls': ?calls, 'inbox': ?inbox});
    _set(
      _snap.copyWith(
        status: 'loading',
        history: history == null
            ? null
            : [
                for (final h in MessengerApi.historyItems(history))
                  h.withoutPresence,
              ],
        calls: calls == null ? null : MessengerApi.callItems(calls),
        inbox: inbox == null ? null : Inbox.fromJson(inbox).messages,
      ),
    );
  }

  Future<void> signOut() async {
    _cache.clear();
    _listRefused = false;
    await chat.messengerStore.write(_cacheKey, '{}');
    _set(const MessengerSnapshot());
  }

  Future<void> dispose() async {
    _disposed = true;
    _later?.cancel();
    _teamStale?.cancel();
    _agentsStale?.cancel();
    _stopOverview?.call();
    _socket?.close();
    await _changes.close();
  }
}
