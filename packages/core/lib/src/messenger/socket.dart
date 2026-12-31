import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../chat/chat_api.dart';
import '../seal_policy.dart';
import '../sealed_channel.dart';

typedef SocketConnect = WebSocketChannel Function(Uri url);

class MessengerSocket {
  MessengerSocket(
    this.url,
    this.token, {
    SocketConnect? connect,
    SealPolicy seal = const SealPolicy(),
  }) : _connect =
           connect ??
           ((u) => SealedChannel(
             WebSocketChannel.connect(
               u,
               protocols: const ['graphql-transport-ws'],
             ),
             () => liveKey(u, policy: seal),
             required: seal.required,
           ));

  final Uri url;
  final Future<String> Function() token;
  final SocketConnect _connect;
  final _subs =
      <
        String,
        (String, Map<String, Object?>, void Function(Map<String, dynamic>))
      >{};
  WebSocketChannel? _ch;
  StreamSubscription<dynamic>? _listen;
  Timer? _retry;
  bool _ready = false;
  bool _opening = false;
  bool _closed = false;
  int _n = 0;
  int _drops = 0;

  void _send(Map<String, Object?> m) => _ch?.sink.add(jsonEncode(m));

  void _start(String id) {
    final s = _subs[id];
    if (s == null) return;
    _send({
      'id': id,
      'type': 'subscribe',
      'payload': {'query': s.$1, 'variables': s.$2},
    });
  }

  Future<void> _open() async {
    if (_ch != null || _opening || _closed) return;
    _opening = true;
    try {
      final chatToken = await token();
      if (_closed) return;
      final ch = _ch = _connect(url);
      _listen = ch.stream.listen(
        (raw) {
          final m = jsonDecode(raw as String) as Map<String, dynamic>;
          switch (m['type']) {
            case 'connection_ack':
              _ready = true;
              _drops = 0;
              _subs.keys.toList().forEach(_start);
            case 'ping':
              _send({'type': 'pong'});
            case 'next':
              final data = (m['payload'] as Map?)?['data'];
              if (data is Map) {
                _subs[m['id']]?.$3(data.cast<String, dynamic>());
              }
          }
        },
        onDone: _dropped,
        onError: (Object _) {},
      );
      _send({
        'type': 'connection_init',
        'payload': {'chatToken': chatToken},
      });
    } on ChatPaused {
      return;
    } on ChatProblem catch (e) {
      if (!chatSessionRefused(e.code)) _dropped();
    } on Object {
      _dropped();
    } finally {
      _opening = false;
    }
  }

  void _dropped() {
    _listen?.cancel();
    _ch = null;
    _ready = false;
    if (_closed || _subs.isEmpty) return;
    _retry?.cancel();
    final wait = min(60, 3 << min(_drops++, 5));
    _retry = Timer(Duration(seconds: wait), _open);
  }

  void Function() subscribe(
    String query,
    Map<String, Object?> variables,
    void Function(Map<String, dynamic>) onData,
  ) {
    final id = '${++_n}';
    _subs[id] = (query, variables, onData);
    if (_ready) {
      _start(id);
    } else {
      unawaited(_open());
    }
    return () {
      if (_subs.remove(id) != null && _ready) {
        _send({'id': id, 'type': 'complete'});
      }
      if (_subs.isEmpty) _drop();
    };
  }

  Future<void> subscribeOnce(
    String query,
    Map<String, Object?> variables,
  ) async {
    final done = Completer<void>();
    late final void Function() stop;
    stop = subscribe(query, variables, (_) {
      if (!done.isCompleted) done.complete();
    });
    await done.future.timeout(const Duration(seconds: 8), onTimeout: () {});
    stop();
  }

  void _drop() {
    _retry?.cancel();
    _listen?.cancel();
    _ch?.sink.close();
    _ch = null;
    _ready = false;
  }

  void close() {
    _closed = true;
    _subs.clear();
    _drop();
  }
}
