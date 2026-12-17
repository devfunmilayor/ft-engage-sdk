import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ft_engage_core/src/envelope.dart';
import 'package:ft_engage_core/src/sealed_channel.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class FakeSocket with StreamChannelMixin<dynamic> implements WebSocketChannel {
  final toClient = StreamController<dynamic>();
  final sent = <String>[];

  @override
  Future<void> get ready => Future.value();

  @override
  Stream<dynamic> get stream => toClient.stream;

  @override
  WebSocketSink get sink => _Sink(sent);

  @override
  String? get protocol => null;

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;
}

class _Sink implements WebSocketSink {
  _Sink(this.log);

  final List<String> log;

  @override
  void add(dynamic data) => log.add(data as String);

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<dynamic> stream) => stream.forEach(add);

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {}

  @override
  Future<void> get done => Future.value();
}

void main() {
  final v =
      jsonDecode(File('test/fixtures/envelope_vector.json').readAsStringSync())
          as Map<String, dynamic>;
  final key = EnvelopeKey(
    v['kid'] as String,
    Uint8List.fromList(base64.decode(v['serverPublicKey'] as String)),
  );
  final vector = v['stream'] as Map<String, dynamic>;
  final priv = Uint8List.fromList(
    base64.decode(v['ephemeralPrivate'] as String),
  );

  test(
    'the SDK seals socket frames to exactly the bytes the server code makes and opens its frames',
    () {
      final s = EnvelopeStream.start(key, privateKey: priv);
      expect(s.hello, vector['hello']);
      for (final f in vector['up'] as List<dynamic>) {
        final m = f as Map<String, dynamic>;
        expect(s.seal(m['plain'] as String), m['frame']);
      }
      for (final f in vector['down'] as List<dynamic>) {
        final m = f as Map<String, dynamic>;
        expect(s.open(m['frame'] as String), m['plain']);
      }
    },
  );

  test(
    'a socket says hello, then everything it sends and receives is sealed',
    () async {
      final raw = FakeSocket();
      final channel = SealedChannel(raw, () async => key, privateKey: priv);
      final got = <dynamic>[];
      channel.stream.listen(got.add);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(jsonDecode(raw.sent.single), vector['hello']);
      raw.toClient.add('{"t":"ready"}');
      await channel.ready;
      final up = vector['up'] as List<dynamic>;
      channel.sink.add((up[0] as Map)['plain']);
      expect(raw.sent.last, (up[0] as Map)['frame']);
      raw.toClient.add(((vector['down'] as List<dynamic>)[0] as Map)['frame']);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(got, [((vector['down'] as List<dynamic>)[0] as Map)['plain']]);
    },
  );

  test(
    'a server with no key leaves the socket plain, and a key that cannot be fetched fails it',
    () async {
      final raw = FakeSocket();
      final plain = SealedChannel(raw, () async => null);
      await plain.ready;
      plain.sink.add('hi');
      expect(raw.sent, ['hi']);
      final down = SealedChannel(
        FakeSocket(),
        () async => throw StateError('down'),
      );
      await expectLater(down.ready, throwsA(isA<StateError>()));
    },
  );

  test(
    'a frame written before the channel is ready waits for the hello and goes out sealed, in order',
    () async {
      final raw = FakeSocket();
      final channel = SealedChannel(raw, () async => key, privateKey: priv);
      channel.stream.listen((_) {});
      final up = vector['up'] as List<dynamic>;
      channel.sink.add((up[0] as Map)['plain']);
      channel.sink.add((up[1] as Map)['plain']);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(raw.sent, hasLength(1), reason: 'only the hello has gone out');
      expect(jsonDecode(raw.sent.single), vector['hello']);
      expect(
        raw.sent.any((f) => f.contains((up[0] as Map)['plain'] as String)),
        isFalse,
      );
      raw.toClient.add('{"t":"ready"}');
      await channel.ready;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(raw.sent.skip(1).toList(), [
        (up[0] as Map)['frame'],
        (up[1] as Map)['frame'],
      ]);
    },
  );

  test(
    'a frame written to a channel that fails is dropped, never sent plain',
    () async {
      final raw = FakeSocket();
      final channel = SealedChannel(raw, () async => throw StateError('down'));
      unawaited(channel.ready.catchError((Object _) {}));
      channel.sink.add('{"type":"connection_init"}');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(raw.sent, isEmpty);
    },
  );

  test('no 64-bit ByteData accessors, which the web build cannot run', () {
    final offenders = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where(
          (f) => RegExp(
            r'\b(get|set)(Uint|Int)64\b',
          ).hasMatch(f.readAsStringSync()),
        );
    expect(offenders.map((f) => f.path), isEmpty);
  });
}
