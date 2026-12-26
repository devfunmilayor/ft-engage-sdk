import 'dart:convert';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

class Server implements Transport, ReadTransport {
  int status = 200;
  String reply = '{"ok":true}';
  final looks = <Map<String, dynamic>>[];
  final reads = <Uri>[];

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    if (url.path != '/v1/app-look') return const TransportResponse(200, '{}');
    looks.add(jsonDecode(body) as Map<String, dynamic>);
    return TransportResponse(status, reply);
  }

  @override
  Future<TransportResponse> get(Uri url, Map<String, String> headers) async {
    reads.add(url);
    return const TransportResponse(200, '{"messages":[]}');
  }
}

class Now implements Clock {
  DateTime at = DateTime.utc(2027);

  @override
  DateTime now() => at;
}

EngageAppLook look({
  Map<String, int>? light,
  Map<String, int>? dark,
  String? family = 'Inter',
}) => EngageAppLook(
  platform: 'android',
  sdk: 'flutter',
  release: true,
  light: light,
  dark: dark,
  family: family,
  baseSize: 14,
  card: 99,
  buttonHeight: 48,
  sources: const {'primary': 'auto'},
);

const green = {'primary': 0xFF0B7A5A, 'surface': 0xFFFFFFFF};
const mint = {'primary': 0xFF7BD8C0, 'surface': 0xFF16181D};

Future<EngageClient> client(
  Server server,
  Now clock, {
  bool shareDesign = true,
  bool requireConsent = false,
  int? renderer,
  MemoryStore? store,
  String appVersion = '3.2.0',
}) => EngageClient.create(
  config: EngageConfig(
    publicKey: testKey,
    endpoint: Uri.parse('https://api.example.com'),
    appVersion: appVersion,
    shareDesign: shareDesign,
    requireConsent: requireConsent,
    renderer: renderer,
  ),
  transport: server,
  storage: store ?? MemoryStore(),
  clock: clock,
);

void main() {
  test('the report holds only the brand values the schema allows', () async {
    final server = Server();
    final c = await client(server, Now());
    expect(
      await c.reportAppLook(
        look(light: {...green, 'textScale': 2}, family: '.SF UI Text'),
      ),
      isTrue,
    );
    expect(server.looks.single, {
      'v': 1,
      'installId': c.installId,
      'platform': 'android',
      'sdk': 'flutter',
      'sdkVersion': sdkVersion,
      'appVersion': '3.2.0',
      'build': 'release',
      'schemes': {
        'light': {'primary': '#0B7A5A', 'surface': '#FFFFFF'},
        'dark': null,
      },
      'type': {'baseSize': 14},
      'shape': {'card': 64},
      'button': {'height': 48},
      'sources': {'primary': 'auto'},
    });
  });

  test('sent on change, at most once a day, with both modes seen', () async {
    final server = Server();
    final clock = Now();
    final store = MemoryStore();
    var c = await client(server, clock, store: store);
    await c.reportAppLook(look(light: green));
    await c.reportAppLook(look(light: green));
    await c.reportAppLook(look(dark: mint));
    expect(server.looks, hasLength(1));
    clock.at = clock.at.add(const Duration(days: 2));
    c = await client(server, clock, store: store);
    await c.reportAppLook(look(dark: mint));
    expect(server.looks, hasLength(2));
    expect(server.looks.last['schemes']['light']['primary'], '#0B7A5A');
    expect(server.looks.last['schemes']['dark']['primary'], '#7BD8C0');
    clock.at = clock.at.add(const Duration(days: 2));
    await c.reportAppLook(look(dark: mint));
    expect(server.looks, hasLength(2));
  });

  test('not sent when switched off or before consent', () async {
    final server = Server();
    final off = await client(server, Now(), shareDesign: false);
    await off.reportAppLook(look(light: green));
    final waiting = await client(server, Now(), requireConsent: true);
    await waiting.reportAppLook(look(light: green));
    expect(server.looks, isEmpty);
    await waiting.setConsent(ConsentState.granted);
    await waiting.reportAppLook(look(light: green));
    expect(server.looks, hasLength(1));
  });

  test('an older server is left alone until the next app version', () async {
    final server = Server()
      ..status = 404
      ..reply = '{"error":"not_found"}';
    final store = MemoryStore();
    final clock = Now();
    var c = await client(server, clock, store: store);
    await c.reportAppLook(look(light: green));
    clock.at = clock.at.add(const Duration(days: 3));
    await c.reportAppLook(look(light: mint));
    expect(server.looks, hasLength(1));
    c = await client(server, clock, store: store, appVersion: '3.3.0');
    await c.reportAppLook(look(light: mint));
    expect(server.looks, hasLength(2));
  });

  test('an unregistered install or a busy server is tried again', () async {
    final server = Server()
      ..status = 404
      ..reply = '{"error":"unknown_install"}';
    final c = await client(server, Now());
    await c.reportAppLook(look(light: green));
    server
      ..status = 429
      ..reply = '{}';
    await c.reportAppLook(look(light: green));
    server.status = 200;
    expect(await c.reportAppLook(look(light: green)), isTrue);
    expect(server.looks, hasLength(3));
  });

  test('a refused report is not sent again', () async {
    final server = Server()..status = 400;
    final clock = Now();
    final c = await client(server, clock);
    await c.reportAppLook(look(light: green));
    clock.at = clock.at.add(const Duration(days: 2));
    await c.reportAppLook(look(light: green));
    expect(server.looks, hasLength(1));
  });

  test('the in-app feed says what can be drawn, only when it can', () async {
    final server = Server();
    final drawing = await client(server, Now(), renderer: 1);
    await drawing.fetchInApp();
    final bare = await client(server, Now());
    await bare.fetchInApp();
    expect(server.reads.first.queryParameters['renderer'], '1');
    expect(server.reads.last.queryParameters.containsKey('renderer'), isFalse);
  });
}
