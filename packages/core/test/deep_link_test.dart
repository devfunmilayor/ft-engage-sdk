import 'dart:async';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

const opened =
    '{"ok":true,"attributed":false,"reengagement":true,"deepLink":null,"deepLinkValue":{"route":"/cards/gold","params":{"id":"gold"},"source":"meta","campaign":"spring","link":"lnk_1","deferred":false,"method":"click_id"}}';
const deferredBody =
    '{"ok":true,"attributed":true,"source":"meta","medium":"cpc","campaign":"spring","method":"probable","confidence":"probable","deepLink":null,"deepLinkValue":{"route":"/cards/gold","params":{"id":"gold"},"source":"meta","campaign":"spring","link":"lnk_1","deferred":true,"method":"probable"}}';

class Answering implements Transport {
  final List<Call> calls = [];
  final Map<String, (int, String)> answers = {};
  Object? failure;

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    calls.add(Call(url, headers, body));
    final fail = failure;
    if (fail is TransportException) throw fail;
    final answer = answers[url.path] ?? (200, '{}');
    return TransportResponse(answer.$1, answer.$2);
  }

  List<Call> to(String path) => calls.where((c) => c.url.path == path).toList();
}

Future<EngageClient> make(
  Answering transport, {
  FakeClock? clock,
  EngageStorage? store,
  bool requireConsent = false,
}) => EngageClient.create(
  config: EngageConfig(
    publicKey: testKey,
    endpoint: Uri.parse('https://api.example.com'),
    requireConsent: requireConsent,
    sync: false,
  ),
  transport: transport,
  storage: store ?? MemoryStore(),
  clock: clock ?? FakeClock(epoch),
  ids: CountingIds(),
);

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  test('a link is reported and delivered to the listener once', () async {
    final transport = Answering()
      ..answers['/v1/attribution/open'] = (200, opened);
    final client = await make(transport);
    final got = <EngageDeepLink>[];
    client.links.stream.listen(got.add);
    final link = await client.handleLink(
      Uri.parse('https://acme.links.example/summer'),
    );
    await settle();
    expect(link?.route, '/cards/gold');
    expect(got, hasLength(1));
    expect(got.single.params, {'id': 'gold'});
    expect(got.single.link, 'lnk_1');
    expect(got.single.deferred, false);
    expect(transport.to('/v1/attribution/open').single.json, {
      'installId': client.installId,
      'url': 'https://acme.links.example/summer',
    });
  });

  test(
    'a link already delivered a moment ago is not delivered again, but is later',
    () async {
      final transport = Answering()
        ..answers['/v1/attribution/open'] = (200, opened);
      final clock = FakeClock(epoch);
      final client = await make(transport, clock: clock);
      final got = <EngageDeepLink>[];
      client.links.stream.listen(got.add);
      final url = Uri.parse('https://acme.links.example/summer');
      await client.handleLink(url);
      await client.handleLink(url);
      await settle();
      expect(
        got,
        hasLength(1),
        reason: 'a replayed launch link navigates once',
      );
      clock.advance(const Duration(minutes: 6));
      await client.handleLink(url);
      await settle();
      expect(got, hasLength(2), reason: 'a later tap is a new open');
    },
  );

  test('only https links count, and nothing is sent without consent', () async {
    final transport = Answering();
    final client = await make(transport);
    expect(await client.handleLink(Uri.parse('myapp://cards/gold')), isNull);
    expect(
      await client.handleLink(Uri.parse('http://acme.links.example/x')),
      isNull,
    );
    expect(
      await client.handleLink(
        Uri.parse('https://acme.links.example/${'a' * 1100}'),
      ),
      isNull,
    );
    final denied = await make(transport, requireConsent: true);
    expect(
      await denied.handleLink(Uri.parse('https://acme.links.example/x')),
      isNull,
    );
    expect(transport.to('/v1/attribution/open'), isEmpty);
  });

  test(
    'a link that arrives before the app listens waits, even across a restart',
    () async {
      final transport = Answering()
        ..answers['/v1/attribution/open'] = (200, opened);
      final store = MemoryStore();
      final first = await make(transport, store: store);
      await first.handleLink(Uri.parse('https://acme.links.example/summer'));
      final restarted = await make(transport, store: store);
      final got = <EngageDeepLink>[];
      restarted.links.stream.listen(got.add);
      await settle();
      expect(
        got.single.route,
        '/cards/gold',
        reason: 'kept until someone listens',
      );
      final again = await make(transport, store: store);
      final more = <EngageDeepLink>[];
      again.links.stream.listen(more.add);
      await settle();
      expect(more, isEmpty, reason: 'delivered once');
    },
  );

  test(
    'offline, the link is kept and tried again later, for a day at most',
    () async {
      final transport = Answering()
        ..failure = const TransportException('offline')
        ..answers['/v1/attribution/open'] = (200, opened);
      final clock = FakeClock(epoch);
      final store = MemoryStore();
      final client = await make(transport, clock: clock, store: store);
      final got = <EngageDeepLink>[];
      client.links.stream.listen(got.add);
      expect(
        await client.handleLink(Uri.parse('https://acme.links.example/a')),
        isNull,
      );
      transport.failure = null;
      await client.retryLinks();
      await settle();
      expect(got.single.route, '/cards/gold');
      await client.retryLinks();
      expect(transport.to('/v1/attribution/open'), hasLength(2));

      transport.failure = const TransportException('offline');
      await client.handleLink(Uri.parse('https://acme.links.example/b'));
      clock.advance(const Duration(hours: 25));
      transport.failure = null;
      await client.retryLinks();
      expect(
        transport.to('/v1/attribution/open'),
        hasLength(3),
        reason: 'a day-old link is dropped',
      );
    },
  );

  test('a refusal is final and a busy server is retried', () async {
    final transport = Answering()
      ..answers['/v1/attribution/open'] = (404, '{"error":"not_found"}');
    final client = await make(transport);
    await client.handleLink(Uri.parse('https://acme.links.example/x'));
    await client.retryLinks();
    expect(transport.to('/v1/attribution/open'), hasLength(1));
    transport.answers['/v1/attribution/open'] = (503, '{}');
    await client.handleLink(Uri.parse('https://acme.links.example/y'));
    transport.answers['/v1/attribution/open'] = (200, opened);
    await client.retryLinks();
    expect(transport.to('/v1/attribution/open'), hasLength(3));
  });

  test(
    'the link that led to the install is delivered once, marked deferred',
    () async {
      final transport = Answering()
        ..answers['/v1/attribution/install'] = (200, deferredBody);
      final store = MemoryStore();
      final client = await make(transport, store: store);
      final got = <EngageDeepLink>[];
      client.links.stream.listen(got.add);
      final result = await client.reportAttribution(referrer: 'ftclick=abc');
      await settle();
      expect(result?.confidence, 'probable');
      expect(result?.deepLinkValue?.route, '/cards/gold');
      expect(got.single.deferred, true);
      expect(got.single.confidence, 'probable');
      expect(got.single.method, 'probable');
      await client.reportAttribution(referrer: 'ftclick=abc');
      await settle();
      expect(
        got,
        hasLength(1),
        reason: 'the remembered answer is not delivered again',
      );
      final other = await make(transport, store: store);
      other.links.stream.listen(got.add);
      await other.reportAttribution(referrer: 'ftclick=abc');
      await settle();
      expect(got, hasLength(1), reason: 'once per install');
    },
  );

  test(
    'a first open on an iPhone asks for a probable match only when there is no other signal',
    () async {
      final transport = Answering()
        ..answers['/v1/attribution/install'] = (
          200,
          '{"ok":true,"attributed":false}',
        );
      final client = await make(transport);
      await client.reportAttribution(probable: true, osVersion: '17.2');
      expect(transport.to('/v1/attribution/install').single.json, {
        'installId': client.installId,
        'probable': true,
        'osVersion': '17.2',
      });
      final other = await make(transport);
      await other.reportAttribution(
        referrer: 'ftclick=abc',
        probable: true,
        osVersion: '17.2',
      );
      expect(transport.to('/v1/attribution/install').last.json, {
        'installId': other.installId,
        'referrer': 'ftclick=abc',
      });
      expect(await other.reportAttribution(), isNull);
    },
  );

  test('a link answer with only the plain deep link still becomes a link', () {
    final route = deepLinkFromBody({'deepLink': '/promo', 'source': 'meta'});
    expect([route?.route, route?.url, route?.source], ['/promo', null, 'meta']);
    final web = deepLinkFromBody({'deepLink': 'https://example.com/a'});
    expect([web?.route, web?.url], [null, 'https://example.com/a']);
    expect(deepLinkFromBody({'deepLink': null, 'deepLinkValue': null}), isNull);
  });
}
