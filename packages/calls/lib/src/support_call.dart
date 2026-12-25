import 'dart:async';
import 'dart:convert';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'hand_signal.dart';
import 'live_link.dart';

const _send =
    r'mutation ($c: ID!, $k: String!, $d: String!) { sendCallSignal(callId: $c, kind: $k, data: $d) }';
const _watch =
    r'subscription ($c: ID!) { callSignals(callId: $c) { kind data } }';

/// A voice call with the app's team on the customer's chat, peer to peer over WebRTC. Start one with
/// [SupportCall.call], or answer the agent's ringing call (`chat.call` in the live chat) with [SupportCall.answer].
class SupportCall {
  SupportCall._(this._client, this._link, this.callId);

  final EngageClient _client;
  final LiveLink _link;
  final String callId;
  RTCPeerConnection? _pc;
  MediaStream? _local;
  void Function()? _stop;
  final _pending = <RTCIceCandidate>[];
  bool _ended = false;
  final _endedController = StreamController<void>.broadcast();

  /// Fires once when the call ends, from either side.
  Stream<void> get ended => _endedController.stream;

  final _connectedController = StreamController<bool>.broadcast();

  /// True when the voice path to the team is up (someone picked up), false if it drops.
  Stream<bool> get connected => _connectedController.stream;

  late final HandSignal _hand = HandSignal(_signal);

  /// True when the team raises a hand on the call, false when they lower it.
  Stream<bool> get teamHand => _hand.team;

  /// Raises or lowers this side's hand so the team sees it.
  Future<void> raiseHand(bool up) => _hand.raise(up);

  /// Every call with the team is recorded, and the team plays a spoken notice when it connects.
  bool get recorded => true;

  /// Routes the call audio to the loudspeaker or the earpiece.
  Future<void> setSpeaker(bool on) => Helper.setSpeakerphoneOn(on);

  static LiveLink? _linkFor(EngageClient client) {
    final id = client.liveIdentity;
    final live = id.live;
    return live == null
        ? null
        : LiveLink(
            live,
            id.publicKey,
            id.installId,
            deviceSecret: id.deviceSecret,
            seal: client.config.seal,
          );
  }

  /// Calls the team. Null without a live endpoint or when the chat has no agent yet. Use [place] to learn why.
  static Future<SupportCall?> call(EngageClient client) async =>
      (await place(client)).call;

  /// Calls the team, or says why not: no agent on the chat yet, minutes used up, the team cannot record, no chat.
  static Future<({SupportCall? call, CallRefusal? refusal})> place(
    EngageClient client,
  ) async {
    final link = _linkFor(client);
    if (link == null) return (call: null, refusal: CallRefusal.unavailable);
    final attempt = await client.placeSupportCall();
    final id = attempt.callId;
    if (id == null) return (call: null, refusal: attempt.refusal);
    if (attempt.merged) {
      final ice = await client.answerSupportCall(id);
      if (ice == null) return (call: null, refusal: CallRefusal.unavailable);
      final joined = SupportCall._(client, link, id);
      await joined._start(ice, offerer: true);
      return (call: joined, refusal: null);
    }
    final c = SupportCall._(client, link, id);
    await c._start(attempt.iceServers, offerer: false);
    return (call: c, refusal: null);
  }

  /// Answers the agent's ringing call.
  static Future<SupportCall?> answer(EngageClient client, String callId) async {
    final link = _linkFor(client);
    if (link == null) return null;
    final ice = await client.answerSupportCall(callId);
    if (ice == null) return null;
    final c = SupportCall._(client, link, callId);
    await c._start(ice, offerer: true);
    return c;
  }

  Future<void> _signal(String kind, String data) =>
      _link.request(_send, {'c': callId, 'k': kind, 'd': data});

  Future<void> _start(
    List<Map<String, dynamic>> iceServers, {
    required bool offerer,
  }) async {
    final pc = _pc = await createPeerConnection({'iceServers': iceServers});
    final local = _local = await navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': false,
    });
    for (final t in local.getAudioTracks()) {
      await pc.addTrack(t, local);
    }
    pc.onConnectionState = (s) {
      if (_connectedController.isClosed) return;
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _connectedController.add(true);
      } else if (s ==
              RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
          s == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _connectedController.add(false);
      }
    };
    pc.onIceCandidate = (c) {
      if (c.candidate != null) {
        unawaited(_signal('candidate', jsonEncode(c.toMap())));
      }
    };
    _stop = _link.subscribe(_watch, {
      'c': callId,
    }, (d) => unawaited(_handle(d['callSignals'] as Map<String, dynamic>)));
    if (offerer) {
      final offer = await pc.createOffer({'offerToReceiveAudio': true});
      await pc.setLocalDescription(offer);
      await _signal('offer', jsonEncode({'type': 'offer', 'sdp': offer.sdp}));
    }
  }

  Future<void> _handle(Map<String, dynamic> s) async {
    final pc = _pc;
    if (pc == null) return;
    final m = jsonDecode(s['data'] as String) as Map<String, dynamic>;
    switch (s['kind']) {
      case 'offer':
        await pc.setRemoteDescription(
          RTCSessionDescription(m['sdp'] as String, 'offer'),
        );
        final answer = await pc.createAnswer({'offerToReceiveAudio': true});
        await pc.setLocalDescription(answer);
        await _signal(
          'answer',
          jsonEncode({'type': 'answer', 'sdp': answer.sdp}),
        );
        await _flush();
      case 'answer':
        await pc.setRemoteDescription(
          RTCSessionDescription(m['sdp'] as String, 'answer'),
        );
        await _flush();
      case 'candidate':
        final c = RTCIceCandidate(
          m['candidate'] as String?,
          m['sdpMid'] as String?,
          m['sdpMLineIndex'] as int?,
        );
        if (await pc.getRemoteDescription() == null) {
          _pending.add(c);
        } else {
          await pc.addCandidate(c);
        }
      case 'hand':
        _hand.heard(s['data'] as String);
      case 'hangup':
        await hangUp(remote: true);
    }
  }

  Future<void> _flush() async {
    for (final c in _pending) {
      await _pc?.addCandidate(c);
    }
    _pending.clear();
  }

  /// Mutes or unmutes the microphone.
  void mute(bool muted) {
    for (final t in _local?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      t.enabled = !muted;
    }
  }

  /// Ends the call for both sides.
  Future<void> hangUp({bool remote = false}) async {
    if (_ended) return;
    _ended = true;
    if (!remote) {
      await _signal('hangup', '{}').catchError((_) => <String, dynamic>{});
    }
    _stop?.call();
    for (final t in _local?.getTracks() ?? const <MediaStreamTrack>[]) {
      await t.stop();
    }
    await _pc?.close();
    await _client.endSupportCall(callId);
    _endedController.add(null);
    await _endedController.close();
    await _connectedController.close();
    await _hand.close();
  }
}
