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

  test(
    'an iPhone first open with no other signal asks for a probable match once, with the OS version',
    () async {
      final t = AttributionTransport(200);
      final (c, store) = await client(t);
      Future<InstallSource> none() async => (referrer: null, appleToken: null);
      for (var i = 0; i < 3; i++) {
        await reportInstallSource(
          c,
          store,
          read: none,
          probable: true,
          osVersion: () => '17.2',
        );
      }
      expect(t.sent.length, 1);
      expect(t.sent.single, {
        'installId': c.installId,
        'probable': true,
        'osVersion': '17.2',
      });
    },
  );

  test(
    'a probable match is not asked for when it is turned off, or when there is a token or referrer',
    () async {
      final off = AttributionTransport(200);
      final (c1, s1) = await client(off);
      await reportInstallSource(
        c1,
        s1,
        read: () async => (referrer: null, appleToken: null),
        osVersion: () => '17.2',
      );
      expect(off.sent, isEmpty);

      final withToken = AttributionTransport(200);
      final (c2, s2) = await client(withToken);
      await reportInstallSource(
        c2,
        s2,
        read: () async => (referrer: null, appleToken: 'tok'),
        probable: true,
        osVersion: () => '17.2',
      );
      expect(withToken.sent.single, {
        'installId': c2.installId,
        'appleToken': 'tok',
      });
    },
  );

  test('a launch after the first never asks for a probable match', () async {
    final t = AttributionTransport(200);
    final (c, store) = await client(t);
    await store.write('install_source.done', '1');
    await reportInstallSource(
      c,
      store,
      read: () async => (referrer: null, appleToken: null),
      probable: true,
      osVersion: () => '17.2',
    );
    expect(t.sent, isEmpty);
  });

  test('the OS version is the major and minor number', () {
    expect(parseOsVersion('Version 17.2 (Build 21C62)'), '17.2');
    expect(parseOsVersion('Version 18 (Build 22A1)'), '18');
    expect(parseOsVersion('Version 16.4.1 (Build 20E252)'), '16.4');
    expect(parseOsVersion('nothing'), isNull);
    expect(parseOsVersion(null), isNull);
  });
}
