import 'dart:convert';
import 'dart:io';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

class _Server extends ScriptedTransport implements ReadTransport {
  int status = 200;
  String body = '{"strictMasking":false}';
  int reads = 0;

  @override
  Future<TransportResponse> get(Uri url, Map<String, String> headers) async {
    if (url.path == '/v1/sdk/settings') reads += 1;
    return TransportResponse(status, body);
  }
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

Future<EngageClient> _asking(
  _Server server, {
  FakeClock? clock,
  EngageStorage? store,
  bool requireConsent = false,
}) async {
  final client = await makeClient(
    transport: server,
    clock: clock,
    store: store,
    requireConsent: requireConsent,
  );
  await client.refreshScreenRules();
  return client;
}

void main() {
  test('conformance: the settings reply is read the same everywhere', () {
    final fixture =
        jsonDecode(
              File(
                '../contracts/fixtures/conformance/sdk_settings.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    for (final c in fixture['cases'] as List<dynamic>) {
      final m = c as Map<String, dynamic>;
      expect(ScreenRules.read(m['body'] as String), m['out']);
    }
  });

  test('the setting is read at start and kept for the next start', () async {
    final store = MemoryStore();
    final first = await _asking(_Server(), store: store);
    await _settle();
    expect(first.screenRules.known, isTrue);
    expect(first.screenRules.strict, isFalse);
    final offline = _Server()..status = 500;
    final second = await _asking(offline, store: store);
    await _settle();
    expect(second.screenRules.strict, isFalse);
  });

  test('a fresh install that cannot read it stays strict', () async {
    final server = _Server()..status = 500;
    final clock = FakeClock(epoch);
    final client = await _asking(server, clock: clock);
    await _settle();
    expect(client.screenRules.known, isFalse);
    expect(client.screenRules.strict, isTrue);
    server.status = 200;
    server.body = '{"strictMasking":true}';
    await client.flush();
    await _settle();
    expect(server.reads, 1);
    clock.advance(const Duration(seconds: 31));
    await client.flush();
    await _settle();
    expect(client.screenRules.known, isTrue);
    expect(client.screenRules.strict, isTrue);
  });

  test('a server without the setting is not asked again', () async {
    final server = _Server()..status = 404;
    final clock = FakeClock(epoch);
    final client = await _asking(server, clock: clock);
    await _settle();
    clock.advance(const Duration(hours: 2));
    await client.flush();
    await _settle();
    expect(server.reads, 1);
    expect(client.screenRules.strict, isTrue);
  });

  test('an app that never reads the screen does not ask', () async {
    final server = _Server();
    final client = await makeClient(transport: server);
    await client.flush();
    await _settle();
    expect(server.reads, 0);
  });

  test('nothing is asked before consent', () async {
    final server = _Server();
    final client = await _asking(server, requireConsent: true);
    await _settle();
    expect(server.reads, 0);
    await client.setConsent(ConsentState.granted);
    await _settle();
    expect(client.screenRules.known, isTrue);
  });
}
