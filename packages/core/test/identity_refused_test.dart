import 'dart:convert';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

class Refusing implements Transport {
  Refusing({required this.sync, this.old = false});

  final bool sync;
  final bool old;
  final List<String> delivered = [];

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    if (url.path == '/v1/identify') {
      return const TransportResponse(401, '{"error":"identity_expired"}');
    }
    if (url.path == '/v1/events') delivered.add('events');
    if (url.path != '/v1/graphql') return const TransportResponse(200, '{}');
    if (!sync) return const TransportResponse(404, '');
    final input =
        ((jsonDecode(body) as Map)['variables'] as Map)['input'] as Map;
    final identify = input['identify'] != null;
    final stopped = old && identify;
    if (!stopped && input['events'] != null) delivered.add('events');
    return TransportResponse(
      200,
      jsonEncode({
        'data': {
          'sync': {
            'done': {
              'register': input['register'] != null,
              'logout': false,
              'identify': identify && !old,
              'identifyError': identify && !old ? 'identity_expired' : null,
              'consents': 0,
              'issues': 0,
              'events': !stopped && input['events'] != null,
              'eventsStatus': 200,
            },
            'stopped': stopped ? {'step': 'identify', 'status': 401} : null,
          },
        },
      }),
    );
  }
}

void main() {
  for (final (name, server) in [
    ('Sync', Refusing(sync: true)),
    ('Sync on an older server', Refusing(sync: true, old: true)),
    ('REST', Refusing(sync: false)),
  ]) {
    test(
      'a refused identity proof does not hold back events ($name)',
      () async {
        final client = await EngageClient.create(
          config: EngageConfig(
            publicKey: testKey,
            endpoint: Uri.parse('https://api.example.com'),
          ),
          transport: server,
          storage: MemoryStore(),
          clock: FakeClock(epoch),
          ids: CountingIds(),
        );
        final refused = <String>[];
        client.onIdentityRefused = refused.add;
        await client.identify('ada', userHash: 'a' * 64);
        await client.track('transfer.sent');
        await client.flush(force: true);
        expect(refused, hasLength(1));
        expect(client.userId, isNull);
        expect(server.delivered, isNotEmpty);
        expect(client.pendingCount, 0);
      },
    );
  }
}
