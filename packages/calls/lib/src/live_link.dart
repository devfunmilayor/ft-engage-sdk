import 'dart:async';
import 'dart:convert';

import 'package:ft_engage_core/ft_engage_core.dart'
    show SealPolicy, SealedChannel, liveKey;
import 'package:web_socket_channel/web_socket_channel.dart';

/// A minimal GraphQL-over-WebSocket (graphql-ws) client for one device. It connects with the public key and install
/// id, carries subscriptions and mutations over one socket, and closes when the last one is done.
class LiveLink {
  LiveLink(
    this.url,
    this.publicKey,
    this.installId, {
    this.deviceSecret,
    WebSocketChannel Function(Uri url)? connect,
    SealPolicy seal = const SealPolicy(),
  }) : _connect =
           connect ??
           ((u) => SealedChannel(
             WebSocketChannel.connect(u, protocols: ['graphql-transport-ws']),
             () => liveKey(u, policy: seal),
             required: seal.required,
           ));

  final Uri url;
  final String publicKey;
  final String installId;
  final String? deviceSecret;
  final WebSocketChannel Function(Uri url) _connect;
  WebSocketChannel? _channel;
  Completer<void>? _ready;
  int _next = 0;
  final _handlers =
      <
        String,
        ({
          void Function(Map<String, dynamic>) data,
          void Function(String) error,
          bool once,
        })
      >{};

  Future<void> _open() {
    final existing = _ready;
    if (existing != null) return existing.future;
    final ready = _ready = Completer<void>();
    final ch = _channel = _connect(url);
    ch.stream.listen(
      (raw) {
        final m = jsonDecode(raw as String) as Map<String, dynamic>;
        final id = m['id'] as String?;
        switch (m['type']) {
          case 'connection_ack':
            if (!ready.isCompleted) ready.complete();
          case 'ping':
            ch.sink.add(jsonEncode({'type': 'pong'}));
          case 'next':
            final h = _handlers[id];
            final payload = m['payload'] as Map<String, dynamic>;
            final errors = payload['errors'] as List<dynamic>?;
            if (h == null) return;
            if (errors != null && errors.isNotEmpty) {
              h.error(
                (errors.first as Map<String, dynamic>)['message'] as String,
              );
            } else {
              h.data(payload['data'] as Map<String, dynamic>);
            }
            if (h.once) _done(id!);
          case 'error' || 'complete':
            if (m['type'] == 'error') _handlers[id]?.error('refused');
            if (id != null) _done(id);
        }
      },
      onDone: () {
        if (!ready.isCompleted) ready.completeError(StateError('closed'));
        _ready = null;
        _channel = null;
      },
    );
    ch.sink.add(
      jsonEncode({
        'type': 'connection_init',
        'payload': {
          'authorization': 'Bearer $publicKey',
          'installId': installId,
          'deviceSecret': ?deviceSecret,
        },
      }),
    );
    return ready.future;
  }

  void _done(String id) {
    _handlers.remove(id);
    if (_handlers.isEmpty) {
      _channel?.sink.close();
      _channel = null;
      _ready = null;
    }
  }

  void _send(String id, String query, Map<String, Object?> variables) =>
      _channel?.sink.add(
        jsonEncode({
          'id': id,
          'type': 'subscribe',
          'payload': {'query': query, 'variables': variables},
        }),
      );

  /// Runs a subscription; the returned function stops it.
  void Function() subscribe(
    String query,
    Map<String, Object?> variables,
    void Function(Map<String, dynamic>) onData, {
    void Function(String)? onError,
  }) {
    final id = '${++_next}';
    _handlers[id] = (data: onData, error: onError ?? (_) {}, once: false);
    _open().then(
      (_) => _send(id, query, variables),
      onError: (_) => onError?.call('unreachable'),
    );
    return () {
      _channel?.sink.add(jsonEncode({'id': id, 'type': 'complete'}));
      _done(id);
    };
  }

  /// Runs a mutation and completes with its data.
  Future<Map<String, dynamic>> request(
    String query,
    Map<String, Object?> variables,
  ) {
    final out = Completer<Map<String, dynamic>>();
    final id = '${++_next}';
    _handlers[id] = (
      data: out.complete,
      error: (m) => out.completeError(StateError(m)),
      once: true,
    );
    _open().then(
      (_) => _send(id, query, variables),
      onError: (Object e) => out.isCompleted ? null : out.completeError(e),
    );
    return out.future;
  }
}
