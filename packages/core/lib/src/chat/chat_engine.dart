import '../http_transport.dart';
import '../exceptions.dart';
import '../seal_policy.dart';
import '../sealed_transport.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import '../storage.dart';
import 'chat_api.dart';
import 'chat_models.dart';
import 'chat_socket.dart';
import '../device_secret.dart';

part 'chat_messenger.dart';

final _rand = Random.secure();
String _clientId() =>
    List.generate(20, (_) => _rand.nextInt(36).toRadixString(36)).join();

class _Outgoing {
  _Outgoing({
    required this.clientId,
    required this.kind,
    required this.body,
    required this.at,
    this.replyTo,
    this.topicId,
    this.bytes,
    this.type,
    this.extra,
    this.to,
  });

  factory _Outgoing.fromJson(Map<String, dynamic> j) => _Outgoing(
    clientId: j['clientId'] as String,
    kind: j['kind'] as String,
    body: j['body'] as String,
    replyTo: j['replyTo'] as String?,
    topicId: j['topicId'] as String?,
    at: DateTime.parse(j['at'] as String),
    to: j['to'] as String?,
  );

  final String clientId;
  final String kind;
  final String body;
  final String? replyTo;
  final String? topicId;
  final DateTime at;
  final Uint8List? bytes;
  final String? type;
  final ChatAttachment? extra;

  /// The chat it was written in, or `new:…` for one not made yet. Null in a queue kept by an older version.
  String? to;

  Map<String, Object?> toJson() => {
    'to': ?to,
    'clientId': clientId,
    'kind': kind,
    'body': body,
    'replyTo': replyTo,
    'topicId': ?topicId,
    'at': at.toIso8601String(),
  };
}

/// The customer's chat with the app's team: offline-first (history cached on the device, messages queued and sent
/// once when back), live while the screen is open, and light on data (media goes straight to storage).
class FtEngageChat {
  FtEngageChat._(this._api, this._store, this._live, this._seal);

  final ChatApi _api;
  final KeyValueStore _store;
  final Uri? _live;
  final SealPolicy _seal;
  final _changes = StreamController<ChatSnapshot>.broadcast();
  ChatSnapshot _snap = const ChatSnapshot();
  final _outbox = <_Outgoing>[];
  final _refused = <ChatMessage>[];
  bool _flushing = false;
  int _failures = 0;
  Timer? _retry;
  Timer? _read;
  Timer? _typingOff;
  DateTime _lastTyping = DateTime(2000);
  bool _visible = false;
  String? _focus;
  ChatSocket? _socket;
  void Function()? _stopLive;
  final _media = <String, String>{};
  bool _pinnedView = false;
  bool _fresh = false;

  /// Moves on each time the chat on screen is changed, so a slow answer for the last one is dropped.
  int _view = 0;
  String _draft = 'new:${_clientId()}';

  /// Starts chat with the console's chat key. [installId] and [store] are shared with analytics when you use
  /// `FtEngage.chat`; on its own the chat keeps its own device id.
  static Future<FtEngageChat> start({
    required String chatKey,
    required String endpoint,
    Uri? liveEndpoint,
    KeyValueStore? store,
    String? installId,
    String? deviceSecret,
    String? userId,
    String? userHash,
    int? userHashExpiresAt,
    String? name,
    String? email,
    ChatHttp? http,
    SealPolicy seal = const SealPolicy(),
  }) async {
    if (seal.required && http != null) {
      throw const EngageConfigException(
        'A custom ChatHttp cannot be sealed: leave http out when sealing is required.',
      );
    }
    final s = store ?? MemoryStore();
    var id = installId ?? await s.read('chat.install');
    if (id == null) {
      id = 'inst_${_clientId()}';
      await s.write('chat.install', id);
    }
    final api = ChatApi(
      endpoint: endpoint,
      chatKey: chatKey,
      installId: id,
      deviceSecret:
          deviceSecret ??
          (installId == null
              ? await keptDeviceSecret(s)
              : await s.read(deviceSecretKey)),
      http:
          http ??
          SealedChatHttp(
            DefaultChatHttp(),
            SealedTransport(
              HttpTransport(),
              endpoint: Uri.parse(endpoint),
              policy: seal,
            ),
          ),
      userId: userId,
      userHash: userHash,
      userHashExpiresAt: userHashExpiresAt,
      name: name,
      email: email,
    );
    api.notify = await s.read('chat.notify') != '0';
    final chat = FtEngageChat._(api, s, liveEndpoint, seal);
    chat._snap = chat._snap.copyWith(notify: api.notify);
    await chat._loadCache();
    unawaited(chat.refresh());
    return chat;
  }

  ChatSnapshot get snapshot => _snap;

  /// The current snapshot first, then every change.
  Stream<ChatSnapshot> get changes async* {
    yield _snap;
    yield* _changes.stream;
  }

  void _set(ChatSnapshot s) {
    _snap = s;
    if (!_changes.isClosed) _changes.add(s);
    unawaited(_saveCache());
  }

  ChatMessage _local(_Outgoing o, {bool refused = false}) => ChatMessage(
    id: o.clientId,
    seq: 0,
    kind: o.kind,
    author: 'customer',
    body: o.body,
    replyTo: o.replyTo,
    attachment: o.type == null
        ? null
        : ChatAttachment(
            key: '',
            mime: o.type!,
            size: o.bytes?.length ?? 0,
            w: o.extra?.w,
            h: o.extra?.h,
            durationMs: o.extra?.durationMs,
            waveform: o.extra?.waveform ?? const [],
            thumb: o.extra?.thumb,
            name: o.extra?.name,
          ),
    clientId: o.clientId,
    at: o.at,
    pending: !refused,
    failed: refused || _failures > 0,
  );

  List<ChatMessage> get _pending => [
    ..._refused,
    for (final o in _outbox)
      if (_here(o.to)) _local(o),
  ];

  /// What is still to go into a chat that is about to be shown.
  List<ChatMessage> _waitingFor(String id) => [
    ..._refused,
    for (final o in _outbox)
      if (o.to == null || o.to == id) _local(o),
  ];

  /// Where a message written now belongs.
  String _target() {
    final c = _snap.conversation;
    if (c != null && !c.ended) return c.id;
    return c == null && _pinnedView && _focus != null ? _focus! : _draft;
  }

  bool _here(String? to) =>
      to == null ||
      to == _target() ||
      (to.startsWith('new:') && _snap.conversation == null && !_pinnedView);

  /// What is kept on the phone belongs to whoever was signed in when it was written.
  Future<void> _forgetOthers() async {
    final owner = await _store.read('chat.owner');
    final user = _api.userId ?? '';
    if (owner == user) return;
    if (owner != null && owner.isNotEmpty) {
      await _store.delete('chat.cache');
      await _store.delete('chat.outbox');
    }
    await _store.write('chat.owner', user);
  }

  Future<void> _loadCache() async {
    await _forgetOthers();
    final outbox = await _store.read('chat.outbox');
    if (outbox != null) {
      _outbox.addAll([
        for (final o in jsonDecode(outbox) as List)
          _Outgoing.fromJson((o as Map).cast<String, dynamic>()),
      ]);
    }
    final raw = await _store.read('chat.cache');
    if (raw == null) {
      _snap = _snap.copyWith(messages: _pending);
      return;
    }
    final j = jsonDecode(raw) as Map<String, dynamic>;
    _snap = _snap.copyWith(
      theme: ChatTheme.fromJson((j['theme'] as Map).cast<String, dynamic>()),
      conversation: () => j['conversation'] is Map
          ? ChatConversation.fromJson(
              (j['conversation'] as Map).cast<String, dynamic>(),
            )
          : null,
    );
    // After the conversation is set, which says what is waiting for it.
    _snap = _snap.copyWith(
      messages: mergeChatMessages([
        for (final m in j['messages'] as List)
          ChatMessage.fromJson((m as Map).cast<String, dynamic>()),
      ], _pending),
    );
  }

  Future<void> _saveCache() async {
    final kept = _snap.messages.where((m) => !m.pending && !m.failed).toList();
    await _store.write(
      'chat.cache',
      jsonEncode({
        'theme': _snap.theme.toJson(),
        'conversation': _snap.conversation?.toJson(),
        'messages': [
          for (final m in kept.skip(max(0, kept.length - 200))) m.toJson(),
        ],
      }),
    );
  }

  Future<void> _saveOutbox() => _store.write(
    'chat.outbox',
    jsonEncode([
      for (final o in _outbox)
        if (o.bytes == null) o.toJson(),
    ]),
  );

  /// Opens the session, catches up on what is new, and sends anything queued.
  Future<void> refresh() async {
    final view = _view;
    try {
      final s = await _api.open();
      if (s.raw['state'] == 'paused') {
        _set(_snap.copyWith(status: 'paused', theme: s.theme));
        return;
      }
      final known = _snap.conversation != null && !_snap.conversation!.ended
          ? _snap.conversation
          : null;
      ChatConversation? current = known;
      if (_pinnedView) {
        current = null;
        for (final c in s.conversations) {
          if (c.id == _focus) current = c;
        }
        current ??= _snap.conversation;
      }
      for (final c in s.conversations) {
        if (current == null && !c.ended && !_fresh && !_pinnedView) current = c;
      }
      for (final c in s.conversations) {
        if (current == null && c.id == _focus) current = c;
      }
      _set(
        _snap.copyWith(
          status: 'ready',
          theme: s.theme,
          dataSaver: s.dataSaver,
          blockScreenshots: s.blockScreenshots,
          earlier: [
            for (final c in s.conversations)
              if (c.ended && c.id != current?.id) c,
          ],
          error: () => null,
        ),
      );
      if (current != null && view == _view) {
        final since = known?.id == current.id ? known!.lastSeq : 0;
        final (conv, msgs, _) = await _api
            .messages(current.id, since: since)
            .onError<ChatProblem>(
              (_, _) => (null, const <ChatMessage>[], false),
              test: (e) => e.code == 'history_off',
            );
        final reread = conv == null || since == 0
            ? const <ChatMessage>[]
            : await _reactionsReread(current.id, since);
        if (conv != null && view == _view) {
          _set(
            _snap.copyWith(
              conversation: () => conv,
              messages: mergeChatMessages(
                since > 0 ? _snap.messages : const [],
                [...reread, ...msgs, ..._pending],
              ),
              hasOlder: since == 0 && msgs.isNotEmpty && msgs.first.seq > 1,
            ),
          );
        }
      }
      if (_visible) unawaited(_goLive());
      await _flush();
    } on ChatPaused catch (e) {
      _stopSocket();
      _set(_snap.copyWith(status: e.state == 'off' ? 'off' : 'paused'));
    } on ChatProblem catch (e) {
      _set(
        chatSessionRefused(e.code)
            ? _snap.copyWith(status: 'off', error: () => e.code)
            : _snap.copyWith(status: 'offline'),
      );
    } on Object {
      _set(_snap.copyWith(status: 'offline'));
    }
  }

  /// A reaction changes a message already held, which asking for newer ones never brings back.
  Future<List<ChatMessage>> _reactionsReread(String id, int held) async {
    if (!_snap.messages.any((m) => m.reactions != null)) return const [];
    try {
      final (_, msgs, _) = await _api.messages(id, before: held + 1);
      return msgs;
    } on Object {
      return const [];
    }
  }

  /// A change to a message from before the oldest one loaded would otherwise appear out of place.
  bool _unloaded(ChatMessage m) =>
      _snap.hasOlder &&
      _snap.messages.isNotEmpty &&
      _snap.messages.first.seq > 0 &&
      m.seq < _snap.messages.first.seq;

  void _stopSocket() {
    _stopLive?.call();
    _stopLive = null;
  }

  /// The chat a notification is about. An open chat still comes first; an ended
  /// one is shown so the person picks up where they left off, and can rate it.
  Future<void> focus(String conversationId) async {
    _focus = conversationId;
    await refresh();
  }

  /// The chat screen appeared: go live and mark what is shown as read.
  void show() {
    _visible = true;
    unawaited(refresh());
    seen();
  }

  /// The chat screen went away: the socket closes; push brings the person back.
  void hide() {
    _visible = false;
    if (_snap.screen == 'on') return;
    _stopLive?.call();
    _stopLive = null;
  }

  bool get _wantLive => _visible || _snap.screen == 'on';

  Future<void> _goLive() async {
    final c = _snap.conversation;
    final url = _live;
    if (_snap.status == 'paused' || _snap.status == 'off') return;
    if (url == null || c == null || c.ended || _stopLive != null) return;
    _socket ??= ChatSocket(url, () => _api.token, seal: _seal)
      ..onClosed = () {
        _stopLive = null;
        if (_wantLive) {
          Timer(const Duration(seconds: 3), () => _wantLive ? _goLive() : null);
        }
      };
    try {
      final stop = await _socket!.events(c.id, c.lastSeq, _onEvent);
      // The chat was changed, or another start won, while this one was connecting.
      if (_snap.conversation?.id != c.id || _stopLive != null) {
        stop();
        return;
      }
      _stopLive = stop;
      if (!_wantLive) hide();
    } on Object {
      _stopLive = null;
    }
  }

  void _onEvent(Map<String, dynamic> e) {
    final c = _snap.conversation;
    switch (e['type']) {
      case 'sync':
        _set(
          _snap.copyWith(
            conversation: () => ChatConversation.fromJson(
              (e['conversation'] as Map).cast<String, dynamic>(),
            ),
            messages: mergeChatMessages(_snap.messages, [
              for (final m in e['messages'] as List)
                ChatMessage.fromJson((m as Map).cast<String, dynamic>()),
            ]),
          ),
        );
      case 'message':
        final m = ChatMessage.fromJson(
          (e['message'] as Map).cast<String, dynamic>(),
        );
        if (_unloaded(m)) return;
        _set(
          _snap.copyWith(
            messages: mergeChatMessages(_snap.messages, [m]),
            agentTyping: m.author == 'agent' || m.author == 'bot'
                ? () => null
                : null,
            conversation: c != null && m.seq > c.lastSeq
                ? () => c.copyWith(lastSeq: m.seq)
                : null,
          ),
        );
        if (_visible) seen();
      case 'cursor':
        if (c != null) {
          _set(
            _snap.copyWith(
              conversation: () => c.copyWith(
                customerDeliveredSeq: (e['customerDeliveredSeq'] as num)
                    .toInt(),
                customerReadSeq: (e['customerReadSeq'] as num).toInt(),
                agentReadSeq: (e['agentReadSeq'] as num).toInt(),
              ),
            ),
          );
        }
      case 'typing':
        _typingOff?.cancel();
        final on = e['on'] == true;
        _set(
          _snap.copyWith(
            agentTyping: () => on
                ? (e['name'] as String? ??
                      (c == null || c.state == 'bot'
                          ? 'AI assistant'
                          : c.agentName ?? 'The team'))
                : null,
          ),
        );
        if (on) {
          _typingOff = Timer(
            const Duration(seconds: 6),
            () => _set(_snap.copyWith(agentTyping: () => null)),
          );
        }
      case 'conversation':
        final next = ChatConversation.fromJson(
          (e['conversation'] as Map).cast<String, dynamic>(),
        );
        final handedOver = c != null && c.state != next.state;
        _set(
          _snap.copyWith(
            conversation: () => next,
            agentTyping: handedOver ? () => null : null,
          ),
        );
        if (next.ended) {
          _set(_snap.copyWith(screen: () => null));
          hide();
        }
      case 'screen':
        _onScreen(e['action'] as String? ?? '', e['data'] as String? ?? '');
    }
  }

  void _queue(_Outgoing o) {
    _outbox.add(o);
    unawaited(_saveOutbox());
    _set(_snap.copyWith(messages: mergeChatMessages(_snap.messages, _pending)));
    unawaited(_flush());
  }

  /// Sends text. Offline it shows at once with a clock and goes when the network is back.
  /// A [topicId] from the project's topics places the chat the message opens.
  void send(String text, {String? replyTo, String? topicId}) {
    final body = text.trim();
    if (body.isEmpty || (_snap.conversation?.ended ?? false)) return;
    _queue(
      _Outgoing(
        to: _target(),
        clientId: _clientId(),
        kind: 'text',
        body: body,
        replyTo: replyTo,
        topicId: topicId,
        at: DateTime.now(),
      ),
    );
  }

  /// Sends a picture, voice note or PDF the screen already compressed.
  void sendMedia(
    String kind,
    Uint8List bytes,
    String type, {
    ChatAttachment? extra,
    String caption = '',
    String? replyTo,
  }) {
    if (_snap.conversation?.ended ?? false) return;
    _queue(
      _Outgoing(
        to: _target(),
        clientId: _clientId(),
        kind: kind,
        body: caption.trim(),
        replyTo: replyTo,
        at: DateTime.now(),
        bytes: bytes,
        type: type,
        extra: extra,
      ),
    );
  }

  /// Feeds one live event as the socket would. For tests.
  void debugLiveEvent(Map<String, dynamic> event) => _onEvent(event);

  void _onScreen(String action, String data) {
    switch (action) {
      case 'ask':
        _set(
          _snap.copyWith(
            screen: () => 'asked',
            screenAskedBy: () => data.isEmpty ? null : data,
          ),
        );
      case 'on':
        _set(_snap.copyWith(screen: () => 'on'));
      case 'declined' || 'stopped' || 'withdrawn':
        _set(
          _snap.copyWith(
            screen: () => null,
            point: () => null,
            highlight: () => null,
          ),
        );
        if (!_visible) hide();
      case 'point':
        final xy = data.split(',').map(double.tryParse).toList();
        if (xy.length == 2 && xy[0] != null && xy[1] != null) {
          _set(
            _snap.copyWith(
              point: () => (x: xy[0]!, y: xy[1]!, at: DateTime.now()),
            ),
          );
        }
      default:
        _onMessengerScreen(action, data);
    }
  }

  /// Answers the team's ask to see this app's screen. Only the app is shared, masked like replay, never the phone.
  Future<void> answerScreenShare({
    required bool accept,
    List<String> tools = const [],
  }) async {
    final c = _snap.conversation;
    if (c == null || _snap.screen != 'asked') return;
    _set(_snap.copyWith(screen: () => accept ? 'on' : null));
    try {
      await _api.call('POST', '/v1/chat/screen', {
        'conversationId': c.id,
        'action': accept ? 'accept' : 'decline',
        if (accept && tools.isNotEmpty) 'tools': tools,
      });
      if (accept) unawaited(_goLive());
    } on Object {
      _set(_snap.copyWith(screen: () => null));
    }
  }

  /// Clears the foul language notice after the customer has seen it.
  void dismissConduct() {
    if (_snap.conduct != null) _set(_snap.copyWith(conduct: () => null));
  }

  /// Stops sharing the screen; the team sees how long it lasted.
  Future<void> stopScreenShare() async {
    final c = _snap.conversation;
    if (c == null || _snap.screen == null) return;
    _set(
      _snap.copyWith(
        screen: () => null,
        point: () => null,
        highlight: () => null,
      ),
    );
    if (!_visible) hide();
    try {
      await _api.call('POST', '/v1/chat/screen', {
        'conversationId': c.id,
        'action': 'stop',
      });
    } on Object {
      return;
    }
  }

  /// Sends one masked frame while sharing (`data:image/png;base64,…`). Never throws; false when it was not taken.
  Future<bool> sendScreenFrame(String dataUrl) async {
    final c = _snap.conversation;
    if (c == null || _snap.screen != 'on') return false;
    try {
      await _api.call('POST', '/v1/chat/screen/frame', {
        'conversationId': c.id,
        'frame': dataUrl,
      });
      return true;
    } on ChatProblem catch (e) {
      if (e.status == 409) _set(_snap.copyWith(screen: () => null));
      return false;
    } on Object {
      return false;
    }
  }

  /// The server will never take this message (too long, chat ended, switched off): drop it rather than retry forever.
  /// Storage refusing an upload link can pass with a fresh link, unless it refused the file itself.
  static bool _permanent(ChatProblem e) =>
      e.status >= 400 &&
      e.status < 500 &&
      ![401, 402, 408, 429].contains(e.status) &&
      (e.code != 'upload_failed' || const [400, 413, 415].contains(e.status));

  /// A reply to a message that was still sending points at its stored copy; anything else not stored is dropped.
  String? _storedId(String? id) {
    if (id == null) return null;
    for (final m in _snap.messages) {
      if (!m.pending && !m.failed && (m.id == id || m.clientId == id)) {
        return m.id;
      }
    }
    return null;
  }

  /// Steps of five, so a large file does not redraw the chat for every packet.
  void _uploaded(_Outgoing o, int sent) {
    final percent = sent * 100 ~/ o.bytes!.length ~/ 5 * 5;
    if (_snap.upload?.clientId == o.clientId &&
        _snap.upload?.percent == percent) {
      return;
    }
    _set(
      _snap.copyWith(upload: () => (clientId: o.clientId, percent: percent)),
    );
  }

  Future<void> _flush() async {
    if (_flushing || _snap.status == 'paused' || _snap.status == 'off') return;
    _flushing = true;
    try {
      while (_outbox.isNotEmpty) {
        final o = _outbox.first;
        final open = _snap.conversation != null && !_snap.conversation!.ended
            ? _snap.conversation!.id
            : null;
        var conversationId = switch (o.to) {
          null => open,
          final to when to.startsWith('new:') => null,
          final to
              when to == _snap.conversation?.id && _snap.conversation!.ended =>
            null,
          final to => to,
        };
        Map<String, Object?>? attachment;
        final Map<String, dynamic> out;
        await _api.open();
        try {
          if (o.bytes != null) {
            final (cid, key) = await _api.upload(
              conversationId,
              o.kind,
              o.type!,
              o.bytes!,
              onSent: (sent) => _uploaded(o, sent),
            );
            _set(_snap.copyWith(upload: () => null));
            conversationId = cid;
            attachment = {...?o.extra?.toJson(), 'key': key}
              ..remove('mime')
              ..remove('size');
          }
          out = await _api.call('POST', '/v1/chat/messages', {
            'conversationId': ?conversationId,
            'clientId': o.clientId,
            'kind': o.kind,
            'body': o.body,
            'replyTo': _storedId(o.replyTo),
            if (conversationId == null) 'topicId': ?o.topicId,
            'attachment': ?attachment,
            'name': ?_api.name,
            'email': ?_api.email,
          });
        } on ChatProblem catch (e) {
          // The team ended that chat while this waited: it starts the next one.
          if (e.code == 'chat_ended' && conversationId != null) {
            o.to = 'new:${o.clientId}';
            await _saveOutbox();
            continue;
          }
          if (!_permanent(e)) rethrow;
          _outbox.removeAt(0);
          await _saveOutbox();
          _refused.add(_local(o, refused: true));
          _set(
            _snap.copyWith(
              error: () => e.code,
              messages: mergeChatMessages([
                for (final m in _snap.messages)
                  if (m.clientId != o.clientId) m,
              ], _pending),
            ),
          );
          if (e.status == 409) scheduleMicrotask(() => unawaited(refresh()));
          continue;
        }
        final onScreen = _here(o.to);
        _outbox.removeAt(0);
        final conv = ChatConversation.fromJson(
          (out['conversation'] as Map).cast<String, dynamic>(),
        );
        // What was queued behind it for the same new chat follows it there.
        if (o.to?.startsWith('new:') ?? false) {
          for (final next in _outbox) {
            if (next.to == o.to) next.to = conv.id;
          }
          if (_draft == o.to) _draft = 'new:${_clientId()}';
        }
        await _saveOutbox();
        if (!onScreen) continue;
        final fresh = _snap.conversation?.id != conv.id;
        final conduct = ChatConduct.fromJson(out['conduct']);
        _set(
          _snap.copyWith(
            conversation: () => conv,
            conduct: conduct == null ? null : () => conduct,
            messages: mergeChatMessages(
              fresh ? _waitingFor(conv.id) : _snap.messages,
              [
                for (final m in out['messages'] as List)
                  ChatMessage.fromJson((m as Map).cast<String, dynamic>()),
              ],
            ),
          ),
        );
        if (fresh && _visible) unawaited(_goLive());
      }
      _failures = 0;
    } on ChatPaused {
      _stopSocket();
      _set(_snap.copyWith(status: 'paused'));
    } on Object catch (e) {
      if (e is ChatProblem && chatSessionRefused(e.code)) {
        _set(_snap.copyWith(status: 'off', error: () => e.code));
        return;
      }
      _failures += 1;
      _set(
        _snap.copyWith(
          status: 'offline',
          messages: mergeChatMessages(_snap.messages, _pending),
        ),
      );
      _retry?.cancel();
      _retry = Timer(Duration(seconds: min(60, 1 << _failures)), refresh);
    } finally {
      if (_snap.upload != null) _set(_snap.copyWith(upload: () => null));
      _flushing = false;
    }
  }

  /// The customer's "Chat notifications" switch, kept on this device. Off: replies do not push to this phone.
  Future<void> setNotifications(bool on) async {
    await _store.write('chat.notify', on ? '1' : '0');
    _api.notify = on;
    _set(_snap.copyWith(notify: on));
    try {
      await _api.open(force: true);
    } catch (_) {}
  }

  /// Call as the person types; at most one signal every 3 seconds.
  void typing() {
    final c = _snap.conversation;
    if (c == null ||
        c.ended ||
        DateTime.now().difference(_lastTyping).inSeconds < 3) {
      return;
    }
    _lastTyping = DateTime.now();
    _socket?.typing(c.id);
  }

  /// Marks what is shown as read (the screen is open, scrolled to the newest message).
  void seen() {
    final c = _snap.conversation;
    final last = _snap.messages
        .where((m) => !m.pending && !m.mine)
        .fold(0, (n, m) => max(n, m.seq));
    if (c == null || last <= c.customerReadSeq) return;
    _read?.cancel();
    _read = Timer(
      const Duration(seconds: 1),
      () => _api
          .call('POST', '/v1/chat/read', {'conversationId': c.id, 'seq': last})
          .catchError((Object _) => <String, dynamic>{}),
    );
  }

  Future<void> _onConversation(
    String path, [
    Map<String, Object?> body = const {},
  ]) async {
    final c = _snap.conversation;
    if (c == null) return;
    try {
      final out = await _api.call('POST', path, {
        'conversationId': c.id,
        ...body,
      });
      if (out['conversation'] is Map) {
        final next = ChatConversation.fromJson(
          (out['conversation'] as Map).cast<String, dynamic>(),
        );
        final now = _snap.conversation;
        // A reply can arrive after the live updates it caused (a handoff is answered `queued`, then a person takes
        // the chat before the reply lands). Never let an older state overwrite a newer one.
        if (now != null &&
            now.id == next.id &&
            _rank(next.state) < _rank(now.state)) {
          return;
        }
        _set(_snap.copyWith(conversation: () => next));
      }
    } on Object catch (e) {
      _set(_snap.copyWith(error: () => '$e'));
    }
  }

  static int _rank(String state) => switch (state) {
    'bot' => 0,
    'queued' => 1,
    'agent' => 2,
    _ => 3,
  };

  /// The messages of an earlier chat, newest page, oldest first. Empty when it cannot be read.
  Future<List<ChatMessage>> transcript(String conversationId) async {
    try {
      final (_, messages, _) = await _api.messages(conversationId);
      return messages;
    } on Object {
      return const [];
    }
  }

  Future<void> talkToPerson() => _onConversation('/v1/chat/handoff');
  Future<void> end() => _onConversation('/v1/chat/end');
  Future<void> rate(int rating, {String? comment}) => _onConversation(
    '/v1/chat/rating',
    {'rating': rating, 'comment': ?comment},
  );

  /// Tells the team about a screenshot or screen recording; the Flutter chat screen calls this for you.
  Future<void> captured(String event) =>
      _onConversation('/v1/chat/capture', {'event': event});

  /// Leaves an ended chat; the next message starts a new one.
  void startNewChat() {
    final c = _snap.conversation;
    if (c == null || !c.ended) return;
    _focus = null;
    _pinnedView = false;
    _view++;
    _draft = 'new:${_clientId()}';
    _refused.clear();
    _set(
      _snap.copyWith(
        earlier: [c, ..._snap.earlier.where((x) => x.id != c.id)],
        conversation: () => null,
        messages: const [],
      ),
    );
  }

  Future<void> remove(String messageId) async {
    if (_refused.any((m) => m.id == messageId)) {
      _refused.removeWhere((m) => m.id == messageId);
      _set(
        _snap.copyWith(
          messages: [
            for (final m in _snap.messages)
              if (m.id != messageId) m,
          ],
        ),
      );
      return;
    }
    try {
      await _api.call('DELETE', '/v1/chat/messages/$messageId');
    } on Object catch (e) {
      _set(_snap.copyWith(error: () => '$e'));
    }
  }

  Future<void> loadOlder() async {
    final c = _snap.conversation;
    final first = _snap.messages
        .where((m) => !m.pending && !m.failed)
        .firstOrNull;
    if (c == null || first == null || !_snap.hasOlder) return;
    final (_, older, more) = await _api.messages(c.id, before: first.seq);
    _set(
      _snap.copyWith(
        messages: mergeChatMessages(older, _snap.messages),
        hasOlder: more,
      ),
    );
  }

  /// A short-lived link to a picture or voice note, cached while valid.
  Future<String?> mediaUrl(String key) async {
    if (key.isEmpty) return null;
    if (_media[key] case final url?) return url;
    try {
      final url = await _api.mediaUrl(key);
      _media[key] = url;
      Timer(const Duration(minutes: 12), () => _media.remove(key));
      return url;
    } on Object {
      return null;
    }
  }

  /// Stops timers and the socket.
  Future<void> dispose() async {
    hide();
    _socket?.close();
    for (final t in [_retry, _read, _typingOff]) {
      t?.cancel();
    }
    await _changes.close();
  }
}
