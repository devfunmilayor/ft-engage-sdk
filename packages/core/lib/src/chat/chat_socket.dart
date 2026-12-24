import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import '../seal_policy.dart';
import '../sealed_channel.dart';

/// graphql-ws for one chat: signs in with the session token, streams chatEvents, sends chatTyping.
class ChatSocket {
  ChatSocket(
    this.url,
    this.token, {
    WebSocketChannel Function(Uri url)? connect,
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
  final String Function() token;
  final WebSocketChannel Function(Uri url) _connect;
  WebSocketChannel? _ch;
  StreamSubscription<dynamic>? _sub;
  var _n = 0;
  final _handlers = <String, void Function(Map<String, dynamic>)>{};
  Completer<void>? _ready;

  Future<void> _open() {
    if (_ready != null) return _ready!.future;
    final ready = _ready = Completer<void>();
    final ch = _ch = _connect(url);
    ch.sink.add(
      jsonEncode({
        'type': 'connection_init',
        'payload': {'chatToken': token()},
      }),
    );
    _sub = ch.stream.listen(
      (raw) {
        final m = jsonDecode(raw as String) as Map<String, dynamic>;
        switch (m['type']) {
          case 'connection_ack':
            if (!ready.isCompleted) ready.complete();
          case 'ping':
            ch.sink.add(jsonEncode({'type': 'pong'}));
          case 'next':
            final data = (m['payload'] as Map?)?['data'];
            if (data is Map) {
              _handlers[m['id']]?.call(data.cast<String, dynamic>());
            }
        }
      },
      onDone: () {
        if (!ready.isCompleted) ready.completeError(StateError('closed'));
        _close(notify: true);
      },
      onError: (Object _) {},
    );
    return ready.future;
  }

  void Function()? onClosed;

  void _close({bool notify = false}) {
    _sub?.cancel();
    _ch?.sink.close();
    _ch = null;
    _ready = null;
    _handlers.clear();
    if (notify) onClosed?.call();
  }

  Future<void Function()> events(
    String conversationId,
    int since,
    void Function(Map<String, dynamic>) onEvent,
  ) async {
    await _open();
    final id = '${++_n}';
    _handlers[id] = (d) =>
        onEvent((d['chatEvents'] as Map).cast<String, dynamic>());
    _ch?.sink.add(
      jsonEncode({
        'id': id,
        'type': 'subscribe',
        'payload': {
          'query':
              r'subscription ($c: ID!, $s: Int) { chatEvents(conversationId: $c, since: $s) }',
          'variables': {'c': conversationId, 's': since},
        },
      }),
    );
    return () {
      _ch?.sink.add(jsonEncode({'id': id, 'type': 'complete'}));
      _handlers.remove(id);
      if (_handlers.isEmpty) _close();
    };
  }

  void typing(String conversationId) {
    if (_ch == null) return;
    _ch!.sink.add(
      jsonEncode({
        'id': 't${++_n}',
        'type': 'subscribe',
        'payload': {
          'query':
              r'mutation ($c: ID!, $t: Boolean!) { chatTyping(conversationId: $c, typing: $t) }',
          'variables': {'c': conversationId, 't': true},
        },
      }),
    );
  }

  void close() => _close();
}
