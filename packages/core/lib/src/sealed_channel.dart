import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'envelope.dart';

final _keys = <String, Future<EnvelopeKey?>>{};

Future<EnvelopeKey?> liveKey(Uri socket) {
  final origin = socket
      .replace(
        scheme: socket.scheme == 'wss' ? 'https' : 'http',
        path: '/v1/envelope/key',
        query: '',
        fragment: '',
      )
      .toString();
  return _keys[origin] ??= http
      .get(Uri.parse(origin))
      .then((r) {
        if (r.statusCode == 404) return null;
        if (r.statusCode != 200) throw StateError('envelope_key_unavailable');
        final j = jsonDecode(r.body) as Map<String, dynamic>;
        return EnvelopeKey(
          j['kid'] as String,
          Uint8List.fromList(base64.decode(j['publicKey'] as String)),
        );
      })
      .catchError((Object e) {
        _keys.remove(origin);
        throw e;
      });
}

class SealedChannel
    with StreamChannelMixin<dynamic>
    implements WebSocketChannel {
  SealedChannel(this._inner, this._load, {this.privateKey}) {
    _inner.stream.listen(
      _onFrame,
      onError: _out.addError,
      onDone: () => _out.close(),
    );
    unawaited(_start());
  }

  final WebSocketChannel _inner;
  final Future<EnvelopeKey?> Function() _load;
  final Uint8List? privateKey;
  final _out = StreamController<dynamic>();
  final _ready = Completer<void>();
  final _ack = Completer<void>();
  EnvelopeStream? _stream;
  var _open = false;

  Future<void> _start() async {
    try {
      await _inner.ready;
      final key = await _load();
      if (key != null) {
        final s = _stream = EnvelopeStream.start(key, privateKey: privateKey);
        _inner.sink.add(jsonEncode(s.hello));
        await _ack.future.timeout(const Duration(seconds: 10));
      }
      _ready.complete();
    } catch (e) {
      if (!_ready.isCompleted) _ready.completeError(e);
      await _inner.sink.close();
    }
  }

  void _onFrame(dynamic raw) {
    final s = _stream;
    if (s == null) return _out.add(raw);
    if (!_open) {
      _open = true;
      return _ack.complete();
    }
    try {
      _out.add(s.open(raw as String));
    } on Object {
      unawaited(_inner.sink.close());
      _out.close();
    }
  }

  @override
  Future<void> get ready => _ready.future;

  @override
  Stream<dynamic> get stream => _out.stream;

  @override
  WebSocketSink get sink => _SealedSink(this);

  @override
  String? get protocol => _inner.protocol;

  @override
  int? get closeCode => _inner.closeCode;

  @override
  String? get closeReason => _inner.closeReason;
}

class _SealedSink implements WebSocketSink {
  _SealedSink(this._c);

  final SealedChannel _c;

  @override
  void add(dynamic data) {
    if (_c._ready.isCompleted) return _send(data);
    // Not ready yet: the key is still being fetched or the server has not said ready. A frame sent now would go out
    // as plain text ahead of the hello, so it waits (in order) until the channel is ready, or is dropped if it fails.
    unawaited(
      _c._ready.future.then((_) => _send(data), onError: (Object _) {}),
    );
  }

  void _send(dynamic data) {
    final s = _c._stream;
    _c._inner.sink.add(s == null ? data : s.seal(data as String));
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _c._inner.sink.addError(error, stackTrace);

  @override
  Future<void> addStream(Stream<dynamic> stream) => stream.forEach(add);

  @override
  Future<void> close([int? closeCode, String? closeReason]) =>
      _c._inner.sink.close(closeCode, closeReason);

  @override
  Future<void> get done => _c._inner.sink.done;
}
