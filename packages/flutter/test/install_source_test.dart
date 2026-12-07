import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';
import 'package:ft_engage_flutter/src/install_source.dart';

class AttributionTransport implements Transport {
  AttributionTransport(this.status);

  int status;
  final List<Map<String, dynamic>> sent = [];

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    if (url.path != '/v1/attribution/install') {
      return const TransportResponse(200, '{}');
    }
    sent.add(jsonDecode(body) as Map<String, dynamic>);
    return TransportResponse(status, '{"attributed":false}');
  }
}

Future<(EngageClient, MemoryStore)> client(AttributionTransport t) async {
  final store = MemoryStore();
  final c = await EngageClient.create(
    config: EngageConfig(
      publicKey: 'pk_test_abcdefghijklmnopqrstuvwxyz012345',
      endpoint: Uri.parse('https://api.example.com'),
      flushInterval: null,
    ),
    transport: t,
    storage: store,
  );
  return (c, store);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the Play referrer is sent once and not again', () async {
    final t = AttributionTransport(200);
    final (c, store) = await client(t);
    Future<InstallSource> read() async =>
        (referrer: 'utm_source=ftengage&ftc=abc', appleToken: null);
    await reportInstallSource(c, store, read: read);
    await reportInstallSource(c, store, read: read);
    expect(t.sent.length, 1);
    expect(t.sent.single['referrer'], 'utm_source=ftengage&ftc=abc');
    expect(t.sent.single['installId'], c.installId);
  });

  test(
    'an Apple token the server cannot read yet is tried on three launches at most',
    () async {
      final t = AttributionTransport(404);
      final (c, store) = await client(t);
      Future<InstallSource> read() async => (referrer: null, appleToken: 'tok');
      for (var i = 0; i < 5; i++) {
        await reportInstallSource(c, store, read: read);
      }
      expect(t.sent.length, 3);
      expect(t.sent.first['appleToken'], 'tok');
    },
  );

  test(
    'nothing to report sends nothing, and forget lets a new install report again',
    () async {
      final t = AttributionTransport(200);
      final (c, store) = await client(t);
      await reportInstallSource(
        c,
        store,
        read: () async => (referrer: null, appleToken: null),
      );
      expect(t.sent, isEmpty);
      await forgetInstallSource(store);
      await reportInstallSource(
        c,
        store,
        read: () async => (referrer: 'r=1', appleToken: null),
      );
      expect(t.sent.length, 1);
    },
  );

  test(
    'without the native side it reports nothing and does not throw',
    () async {
      expect(await readInstallSource(), (referrer: null, appleToken: null));
    },
  );
}
