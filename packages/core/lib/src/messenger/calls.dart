import 'dart:async';

import '../chat/chat_api.dart';
import 'api.dart';
import 'json.dart';
import 'socket.dart';

typedef CallSignal = Future<void> Function(String kind, String data);

abstract interface class CallAudio {
  Future<void> start(
    List<Map<String, dynamic>> iceServers, {
    required bool offerer,
  });
  Future<void> handle(String kind, String data);
  Stream<bool> get connected;
  void mute(bool muted);
  Future<void> speaker(bool on);
  Future<void> close();
}

typedef CallAudioFactory = CallAudio Function(CallSignal signal);

enum CallPhase { ringing, connecting, connected, ended, refused }

const _watch =
    r'subscription ($c: ID!) { callSignals(callId: $c) { kind data } }';
const _signal =
    r'mutation ($c: ID!, $k: String!, $d: String!) { sendCallSignal(callId: $c, kind: $k, data: $d) }';

class MessengerCall {
  MessengerCall(
    this._api,
    this._socket,
    this._audioOf, {
    this.retryEvery = const Duration(milliseconds: 500),
  });

  final MessengerApi _api;
  final MessengerSocket _socket;
  final CallAudioFactory _audioOf;
  final Duration retryEvery;
  final _changes = StreamController<CallPhase>.broadcast();
  CallAudio? _audio;
  void Function()? _stop;
  StreamSubscription<bool>? _connected;
  CallPhase phase = CallPhase.connecting;
  String? callId;
  String? refusal;
  DateTime? connectedAt;
  bool muted = false;
  bool speakerOn = false;

  Stream<CallPhase> get changes => _changes.stream;

  void _to(CallPhase next) {
    if (phase == CallPhase.ended || _changes.isClosed) return;
    phase = next;
    _changes.add(next);
  }

  Future<Map<String, dynamic>> _retrying(
    Future<Map<String, dynamic>> Function() work,
  ) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await work();
      } on ChatProblem catch (e) {
        if (e.status != 409 || e.code != 'not_ready' || attempt > 7) rethrow;
        await Future<void>.delayed(retryEvery);
      }
    }
  }

  Future<void> start(String conversationId) => _open(() async {
    final j = await _api.startCall(conversationId);
    final id = asMap(j['call'])!['id'] as String;
    callId = id;
    if (j['merged'] == true) {
      return (await _retrying(() => _api.callAction(id, 'answer')), true);
    }
    return (j, false);
  });

  Future<void> answer(String id) => _open(() async {
    callId = id;
    return (await _retrying(() => _api.callAction(id, 'answer')), true);
  });

  Future<void> _open(
    Future<(Map<String, dynamic>, bool)> Function() place,
  ) async {
    try {
      final (j, offerer) = await place();
      final audio = _audio = _audioOf(
        (kind, data) =>
            _socket.subscribeOnce(_signal, {'c': callId, 'k': kind, 'd': data}),
      );
      _connected = audio.connected.listen((up) {
        if (up) connectedAt ??= DateTime.now();
        _to(up ? CallPhase.connected : CallPhase.connecting);
      });
      _stop = _socket.subscribe(_watch, {'c': callId}, (d) {
        final s = asMap(d['callSignals']);
        if (s == null) return;
        if (s['kind'] == 'hangup') {
          unawaited(end(remote: true));
        } else {
          unawaited(audio.handle(s['kind'] as String, s['data'] as String));
        }
      });
      await audio.start(asMaps(j['iceServers']), offerer: offerer);
    } on ChatProblem catch (e) {
      refusal = e.code;
      _to(CallPhase.refused);
    } on Object {
      refusal = 'unavailable';
      _to(CallPhase.refused);
      await _release();
    }
  }

  void mute(bool value) {
    muted = value;
    _audio?.mute(value);
    _to(phase);
  }

  Future<void> speaker(bool value) async {
    speakerOn = value;
    await _audio?.speaker(value);
    _to(phase);
  }

  Future<void> _release() async {
    _stop?.call();
    _stop = null;
    await _connected?.cancel();
    final audio = _audio;
    _audio = null;
    await audio?.close();
  }

  Future<void> end({bool remote = false, String action = 'end'}) async {
    if (phase == CallPhase.ended) return;
    final id = callId;
    _to(CallPhase.ended);
    if (!remote && id != null) {
      try {
        if (_stop != null) {
          await _socket.subscribeOnce(_signal, {
            'c': id,
            'k': 'hangup',
            'd': '{}',
          });
        }
        await _api.callAction(id, action);
      } on Object {
        refusal = 'end_failed';
      }
    }
    await _release();
  }

  Future<void> dispose() async {
    await end();
    await _changes.close();
  }
}
