import 'dart:convert';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Answers Sync like the server: every step it was sent succeeds, unless told to stop at events.
class SyncServer implements Transport {
  final List<Map<String, Object?>> inputs = [];
  final List<String> paths = [];
  int? stopEventsWith;
  bool hasSync = true;

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    paths.add(url.path);
    if (url.path != '/v1/graphql') return const TransportResponse(200, '{}');
    if (!hasSync) return const TransportResponse(404, '');
    final request = jsonDecode(body) as Map<String, Object?>;
    expect(request['id'], 'Sync.v1');
    expect(request.containsKey('query'), isFalse);
    final input = ((request['variables'] as Map)['input'] as Map)
        .cast<String, Object?>();
    inputs.add(input);
    final stop = input['events'] != null ? stopEventsWith : null;
    final done = {
      'register': input['register'] != null,
      'logout': input['logout'] == true,
      'identify': input['identify'] != null,
      'consents': (input['consents'] as List?)?.length ?? 0,
      'issues': (input['issues'] as List?)?.length ?? 0,
      'events': input['events'] != null && stop == null,
      'eventsStatus': input['events'] == null ? 0 : (stop ?? 200),
    };
    return TransportResponse(
      200,
      jsonEncode({
        'data': {
          'sync': {
            'done': done,
            'stopped': stop == null ? null : {'step': 'events', 'status': stop},
            'inApp': null,
          },
        },
      }),
    );
  }
}

Future<EngageClient> syncClient(SyncServer server) => EngageClient.create(
  config: EngageConfig(
    publicKey: testKey,
    endpoint: Uri.parse('https://api.example.com'),
  ),
  transport: server,
  storage: MemoryStore(),
  clock: FakeClock(epoch),
  ids: CountingIds(),
);

void main() {
  test(
    'a flush is one Sync request with identity and events, and no REST calls',
    () async {
      final server = SyncServer();
      final client = await syncClient(server);
      await client.identify('ada', email: 'ada@example.com');
      await client.track('transfer.sent');
      final result = await client.flush();
      expect(server.paths.toSet(), {'/v1/graphql'});
      expect(server.inputs.any((i) => i['identify'] != null), isTrue);
      expect(server.inputs.last['events'], isNotNull);
      expect(result.sent, 1);
      final count = server.inputs.length;
      await client.flush();
      expect(server.inputs, hasLength(count), reason: 'nothing left to send');
    },
  );

  test(
    'when Sync stops at events, the registration is not resent and the events are retried',
    () async {
      final server = SyncServer()..stopEventsWith = 429;
      final client = await syncClient(server);
      await client.track('cart.viewed');
      final first = await client.flush();
      expect(first.lastStatus, 429);
      expect(first.pending, 1);
      server.stopEventsWith = null;
      final second = await client.flush(force: true);
      expect(server.inputs.last['register'], isNull);
      expect(second.sent, 1);
      expect(second.pending, 0);
    },
  );

  test(
    'events the server rejects as invalid are dropped, not retried',
    () async {
      final client = await EngageClient.create(
        config: EngageConfig(
          publicKey: testKey,
          endpoint: Uri.parse('https://api.example.com'),
        ),
        transport: _Rejecting(),
        storage: MemoryStore(),
        clock: FakeClock(epoch),
        ids: CountingIds(),
      );
      await client.track('bad');
      final result = await client.flush();
      expect(result.dropped, 1);
      expect(result.pending, 0);
    },
  );

  test(
    'a server without Sync gets the REST calls and the SDK stops trying Sync',
    () async {
      final server = SyncServer()..hasSync = false;
      final client = await syncClient(server);
      await client.track('app.opened');
      await client.flush();
      await client.track('cart.viewed');
      await client.flush();
      expect(server.paths.where((p) => p == '/v1/graphql'), hasLength(1));
      expect(server.paths.where((p) => p == '/v1/events'), hasLength(2));
    },
  );
}

class _Rejecting implements Transport {
  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    final input =
        ((jsonDecode(body) as Map)['variables'] as Map)['input'] as Map;
    return TransportResponse(
      200,
      jsonEncode({
        'data': {
          'sync': {
            'done': {
              'register': input['register'] != null,
              'logout': false,
              'identify': false,
              'consents': 0,
              'issues': 0,
              'events': input['events'] != null,
              'eventsStatus': input['events'] != null ? 422 : 0,
            },
            'stopped': null,
            'inApp': null,
          },
        },
      }),
    );
  }
}
