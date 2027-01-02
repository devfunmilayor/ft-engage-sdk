part of 'messenger.dart';

extension MessengerLists on EngageMessengerData {
  Future<void> _guard(Future<void> Function() work) async {
    try {
      await work();
      if (const ['offline', 'loading', 'signin'].contains(_snap.status)) {
        _set(_snap.copyWith(status: 'ready'));
      }
    } on ChatPaused catch (e) {
      _set(_snap.copyWith(status: e.state == 'off' ? 'off' : 'paused'));
    } on ChatProblem catch (e) {
      if (chatSessionRefused(e.code)) {
        _listRefused = true;
        _set(_snap.copyWith(status: 'signin'));
      } else if (e.code.endsWith('_off')) {
        await loadState();
      } else if (e.status == 404 || e.status == 501) {
        _set(_snap.copyWith(status: 'ready'));
      } else {
        _set(_snap.copyWith(status: 'offline'));
      }
    } on Object {
      _set(_snap.copyWith(status: 'offline'));
    }
  }

  Future<void> loadState() async {
    try {
      final j = await api.state();
      _cache['state'] = j;
      await _applyState(j);
      await _save();
    } on ChatPaused catch (e) {
      _set(_snap.copyWith(status: e.state == 'off' ? 'off' : 'paused'));
    } on ChatProblem catch (e) {
      if (chatSessionRefused(e.code)) {
        _set(_snap.copyWith(status: 'signin'));
        return;
      }
      if (chat.messengerApi.token.isEmpty) {
        _set(_snap.copyWith(status: 'offline'));
        return;
      }
      final session = (await chat.messengerApi.open()).raw;
      if (session['features'] != null) await _applyState(session);
      _set(_snap.copyWith(status: e.status >= 500 ? 'offline' : 'ready'));
    } on Object {
      _set(_snap.copyWith(status: 'offline'));
    }
  }

  Future<void> loadHistory({String? query, bool more = false}) =>
      _guard(() async {
        final q = query ?? _snap.query;
        final asked = ++_searches;
        final j = await api.history(
          query: q,
          cursor: more ? _snap.historyCursor : null,
        );
        if (asked != _searches) return;
        final items = MessengerApi.historyItems(j);
        _listRefused = false;
        if (q.isEmpty && !more) _cache['history'] = j;
        _set(
          _snap.copyWith(
            query: q,
            history: more ? [...?_snap.history, ...items] : items,
            historyCursor: () => asText(j['nextCursor']),
          ),
        );
        _ageAgents();
        await _save();
      });

  Future<void> loadCalls({CallFilter? filter, bool more = false}) =>
      _guard(() async {
        final f = filter ?? _snap.filter;
        if (f != _snap.filter) {
          _set(_snap.copyWith(filter: f, calls: const []));
        }
        final j = await api.calls(f, cursor: more ? _snap.callsCursor : null);
        _listRefused = false;
        if (_snap.filter != f) return;
        final items = MessengerApi.callItems(j);
        if (f == CallFilter.all && !more) _cache['calls'] = j;
        _set(
          _snap.copyWith(
            calls: more ? [...?_snap.calls, ...items] : items,
            callsCursor: () => asText(j['nextCursor']),
          ),
        );
        await _save();
      });

  Future<void> seeCalls() => _guard(() async {
    if ((_snap.badges.missedCalls ?? 0) == 0) return;
    await api.callsSeen();
    _set(
      _snap.copyWith(
        badges: MessengerBadges(
          chats: _snap.badges.chats,
          inbox: _snap.badges.inbox,
          missedCalls: 0,
        ),
      ),
    );
  });

  Future<void> removeCall(String? id) => _guard(() async {
    await api.removeCall(id);
    _set(
      _snap.copyWith(
        calls: [
          for (final c in _snap.calls ?? const <CallItem>[])
            if (id != null && c.id != id) c,
        ],
      ),
    );
    await loadCalls();
  });

  Future<void> loadTickets({bool more = false}) async {
    if (_snap.ticketsFailed) _set(_snap.copyWith(ticketsFailed: false));
    try {
      final j = await api.tickets(cursor: more ? _snap.ticketsCursor : null);
      final items = MessengerApi.ticketItems(j);
      _set(
        _snap.copyWith(
          tickets: more ? [...?_snap.tickets, ...items] : items,
          ticketsCursor: () => asText(j['nextCursor']),
        ),
      );
    } on ChatProblem catch (e) {
      if (e.code == 'tickets_off') {
        await loadState();
      } else {
        _set(_snap.copyWith(ticketsFailed: true));
      }
    } on Object {
      _set(_snap.copyWith(ticketsFailed: true));
    }
  }

  /// One ticket with its timeline, or null when it cannot be read now.
  Future<TicketItem?> ticket(String id) async {
    try {
      return TicketItem.fromJson(await api.ticket(id));
    } on Object {
      return null;
    }
  }

  Future<void> loadInbox() => _guard(() async {
    final Map<String, dynamic> j;
    try {
      j = await api.inbox();
    } on ChatProblem catch (e) {
      if (!chatSessionRefused(e.code) || chat.messengerApi.token.isEmpty) {
        rethrow;
      }
      _cache.remove('inbox');
      _set(_snap.copyWith(inbox: const [], inboxSignIn: true));
      await _save();
      return;
    }
    _cache['inbox'] = j;
    _set(_snap.copyWith(inbox: Inbox.fromJson(j).messages, inboxSignIn: false));
    await _save();
  });

  Future<void> readInbox(List<String> ids) => _inbox('read', ids, [
    for (final m in _snap.inbox ?? const <InboxMessage>[])
      ids.contains(m.id) ? m.copyWith(read: true) : m,
  ]);

  Future<void> removeInbox(List<String> ids) => _inbox('delete', ids, [
    for (final m in _snap.inbox ?? const <InboxMessage>[])
      if (!ids.contains(m.id)) m,
  ]);

  Future<void> _inbox(
    String action,
    List<String> ids,
    List<InboxMessage> next,
  ) {
    if (ids.isEmpty) return Future.value();
    _set(
      _snap.copyWith(
        inbox: next,
        badges: MessengerBadges(
          chats: _snap.badges.chats,
          missedCalls: _snap.badges.missedCalls,
          inbox: _snap.badges.inbox == null
              ? null
              : next.where((m) => !m.read).length,
        ),
      ),
    );
    return _guard(() async {
      for (var i = 0; i < ids.length; i += 100) {
        await api.inboxAction(action, ids.sublist(i, min(i + 100, ids.length)));
      }
    });
  }
}
