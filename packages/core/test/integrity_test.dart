import 'dart:convert';
import 'dart:io';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

class _IntegrityServer extends ScriptedTransport implements ReadTransport {
  _IntegrityServer(this.serverRisk);

  final int serverRisk;
  final List<Map<String, Object?>> reports = [];

  @override
  Future<TransportResponse> get(Uri url, Map<String, String> headers) async =>
      TransportResponse(200, jsonEncode({'nonce': 'N' * 43}));

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    if (url.path == '/v1/integrity') {
      reports.add(jsonDecode(body) as Map<String, Object?>);
      return TransportResponse(
        200,
        jsonEncode({'risk': serverRisk, 'verified': true}),
      );
    }
    return super.post(url, headers, body);
  }
}

void main() {
  consentTests();
  test('risk and bands match the shared cases', () {
    final fixture =
        jsonDecode(
              File(
                '../contracts/fixtures/conformance/integrity.json',
              ).readAsStringSync(),
            )
            as Map<String, Object?>;
    for (final raw in fixture['cases']! as List) {
      final c = raw as Map<String, Object?>;
      expect(riskOf((c['checks']! as List).cast<String>()), c['risk']);
      expect(bandOf(c['risk']! as int), c['band']);
    }
  });

  test(
    'reports with the attestation once a day and tracks a band change',
    () async {
      final server = _IntegrityServer(60);
      final clock = FakeClock(epoch);
      final client = await makeClient(transport: server, clock: clock);
      Future<IntegrityResult?> check() => client.checkIntegrity(
        platform: 'android',
        checks: () => ['root', 'debugger', 'root'],
        token: (nonce) async => {
          'kind': 'play_integrity',
          'value': 'token-for-$nonce',
        },
      );
      final first = await check();
      expect(first?.risk, 60);
      expect(first?.band, 'high');
      expect(first?.checks, ['root', 'debugger']);
      expect(server.reports.single['token'], {
        'kind': 'play_integrity',
        'value': 'token-for-${'N' * 43}',
      });
      expect(await check(), isNull, reason: 'once a day');
      clock.advance(const Duration(days: 1, seconds: 1));
      await check();
      await client.flush(force: true);
      final events = [
        for (final call in server.to('/v1/events'))
          for (final e
              in (jsonDecode(call.body) as Map<String, Object?>)['events']!
                  as List)
            if ((e as Map)['name'] == 'app.integrity') e,
      ];
      expect(events, hasLength(1));
      expect((events.single['props'] as Map)['checks'], 'root,debugger');
    },
  );

  test('nothing is checked without consent', () async {
    final server = _IntegrityServer(0);
    final client = await makeClient(transport: server, requireConsent: true);
    expect(
      await client.checkIntegrity(
        platform: 'ios',
        checks: () => const [],
        force: true,
      ),
      isNull,
    );
    expect(server.reports, isEmpty);
  });
}

class _ConsentServer extends ScriptedTransport {
  bool up = true;
  final List<Map<String, Object?>> consents = [];

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    if (url.path != '/v1/consent') return super.post(url, headers, body);
    if (!up) throw const TransportException('offline');
    final sent = jsonDecode(body) as Map<String, Object?>;
    consents.add(sent);
    return TransportResponse(
      200,
      jsonEncode({
        'receipts': [
          for (final e in (sent['purposes']! as Map).entries)
            {
              'id': 'r',
              'purpose': e.key,
              'status': e.value == true ? 'granted' : 'denied',
              'url': 'https://x',
            },
        ],
      }),
    );
  }
}

void consentTests() {
  test(
    'consent choices become receipts, and are kept and sent later when offline',
    () async {
      final server = _ConsentServer();
      final client = await makeClient(transport: server);
      final receipts = await client.recordConsent({
        'analytics': true,
        'marketing_email': false,
      }, language: 'en-NG');
      expect(
        [
          for (final r in receipts!) [r['purpose'], r['status']],
        ],
        [
          ['analytics', 'granted'],
          ['marketing_email', 'denied'],
        ],
      );
      expect(server.consents.single['language'], 'en-NG');
      server.up = false;
      expect(await client.recordConsent({'analytics': false}), isNull);
      server.up = true;
      await client.flush(force: true);
      expect(
        [for (final c in server.consents) c['purposes']],
        [
          {'analytics': true, 'marketing_email': false},
          {'analytics': false},
        ],
      );
    },
  );
}
