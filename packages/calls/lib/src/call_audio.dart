import 'dart:async';
import 'dart:convert';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

/// Voice for the messenger's calls. Pass it to the messenger: `EngageMessenger.open(context, chat, calls: engageCallAudio)`.
CallAudio engageCallAudio(CallSignal signal) => _WebRtcAudio(signal);

class _WebRtcAudio implements CallAudio {
  _WebRtcAudio(this._signal);

  final CallSignal _signal;
  final _connected = StreamController<bool>.broadcast();
  final _pending = <RTCIceCandidate>[];
  final _early = <(String, String)>[];
  RTCPeerConnection? _pc;
  MediaStream? _local;
  bool _ready = false;
  bool _closed = false;
  bool _muted = false;

  @override
  Stream<bool> get connected => _connected.stream;

  @override
  Future<void> start(
    List<Map<String, dynamic>> iceServers, {
    required bool offerer,
  }) async {
    final pc = await createPeerConnection({'iceServers': iceServers});
    if (_closed) return pc.close();
    _pc = pc;
    final local = await navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': false,
    });
    _local = local;
    if (_closed) return _stopTracks();
    for (final track in local.getAudioTracks()) {
      track.enabled = !_muted;
      await pc.addTrack(track, local);
    }
    pc.onConnectionState = (s) {
      if (_connected.isClosed) return;
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _connected.add(true);
      } else if (s ==
              RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
          s == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _connected.add(false);
      }
    };
    pc.onIceCandidate = (c) {
      if (c.candidate != null) {
        unawaited(_send('candidate', jsonEncode(c.toMap())));
      }
    };
    _ready = true;
    if (offerer) {
      final offer = await pc.createOffer({'offerToReceiveAudio': true});
      await pc.setLocalDescription(offer);
      await _send('offer', jsonEncode({'type': 'offer', 'sdp': offer.sdp}));
    }
    for (final (kind, data) in List.of(_early)) {
      await handle(kind, data);
    }
    _early.clear();
  }

  Future<void> _send(String kind, String data) async {
    try {
      await _signal(kind, data);
    } on Object {
      if (!_connected.isClosed) _connected.add(false);
    }
  }

  @override
  Future<void> handle(String kind, String data) async {
    final pc = _pc;
    if (_closed) return;
    if (pc == null || !_ready) {
      _early.add((kind, data));
      return;
    }
    if (kind != 'offer' && kind != 'answer' && kind != 'candidate') return;
    final m = jsonDecode(data) as Map<String, dynamic>;
    if (kind == 'candidate') {
      final candidate = RTCIceCandidate(
        m['candidate'] as String?,
        m['sdpMid'] as String?,
        m['sdpMLineIndex'] as int?,
      );
      if (await pc.getRemoteDescription() == null) {
        _pending.add(candidate);
      } else {
        await pc.addCandidate(candidate);
      }
      return;
    }
    await pc.setRemoteDescription(
      RTCSessionDescription(m['sdp'] as String, kind),
    );
    if (kind == 'offer') {
      final answer = await pc.createAnswer({'offerToReceiveAudio': true});
      await pc.setLocalDescription(answer);
      await _send('answer', jsonEncode({'type': 'answer', 'sdp': answer.sdp}));
    }
    for (final candidate in _pending) {
      await pc.addCandidate(candidate);
    }
    _pending.clear();
  }

  @override
  void mute(bool muted) {
    _muted = muted;
    for (final t in _local?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      t.enabled = !muted;
    }
  }

  @override
  Future<void> speaker(bool on) => Helper.setSpeakerphoneOn(on);

  Future<void> _stopTracks() async {
    for (final t in _local?.getTracks() ?? const <MediaStreamTrack>[]) {
      await t.stop();
    }
    await _local?.dispose();
    _local = null;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _stopTracks();
    await _pc?.close();
    await _connected.close();
  }
}
