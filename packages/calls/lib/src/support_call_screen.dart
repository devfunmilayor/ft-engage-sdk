import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

import 'support_call.dart';

enum _Phase { consent, calling, connected, refused, ended }

/// Opens the call screen: place a call to the team, or answer the one that is ringing when [answerCallId] is given.
/// Every call with the team is recorded, which the screen says before the call is placed and while it runs.
Future<void> showSupportCall(
  BuildContext context,
  EngageClient client, {
  String? answerCallId,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) =>
        SupportCallScreen(client: client, answerCallId: answerCallId),
  ),
);

class SupportCallScreen extends StatefulWidget {
  const SupportCallScreen({super.key, required this.client, this.answerCallId});

  final EngageClient client;
  final String? answerCallId;

  @override
  State<SupportCallScreen> createState() => _SupportCallScreenState();
}

class _SupportCallScreenState extends State<SupportCallScreen> {
  late _Phase _phase = widget.answerCallId == null
      ? _Phase.consent
      : _Phase.calling;
  SupportCall? _call;
  CallRefusal? _refusal;
  final _subs = <StreamSubscription<Object?>>[];
  Timer? _clock;
  var _seconds = 0;
  var _muted = false;
  var _speaker = false;
  var _handUp = false;
  var _teamHand = false;
  var _asked = false;

  @override
  void initState() {
    super.initState();
    if (widget.answerCallId != null) unawaited(_begin());
  }

  @override
  void dispose() {
    _clock?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    unawaited(_call?.hangUp());
    super.dispose();
  }

  Future<void> _begin() async {
    setState(() => _phase = _Phase.calling);
    final id = widget.answerCallId;
    SupportCall? call;
    CallRefusal? refusal;
    try {
      if (id == null) {
        final placed = await SupportCall.place(widget.client);
        call = placed.call;
        refusal = placed.refusal;
      } else {
        call = await SupportCall.answer(widget.client, id);
        refusal = call == null ? CallRefusal.unavailable : null;
      }
    } on Object {
      refusal = CallRefusal.unavailable;
    }
    if (!mounted) return unawaited(call?.hangUp());
    if (call == null) {
      return setState(() {
        _refusal = refusal ?? CallRefusal.unavailable;
        _phase = _Phase.refused;
      });
    }
    _call = call;
    _subs
      ..add(call.connected.listen(_onConnected))
      ..add(
        call.teamHand.listen((v) {
          if (mounted) setState(() => _teamHand = v);
        }),
      )
      ..add(call.ended.listen((_) => _finish()));
  }

  void _onConnected(bool up) {
    if (!mounted || !up || _phase == _Phase.connected) return;
    setState(() => _phase = _Phase.connected);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _seconds += 1);
    });
  }

  void _finish() {
    if (!mounted || _phase == _Phase.ended) return;
    setState(() => _phase = _Phase.ended);
    Future<void>.delayed(const Duration(milliseconds: 700), () {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  Future<void> _end() async {
    await _call?.hangUp();
    _finish();
    if (_call == null && mounted) Navigator.of(context).maybePop();
  }

  Future<void> _askForPerson() async {
    final result = await widget.client.talkToPerson();
    if (mounted) setState(() => _asked = result == Handoff.connecting);
  }

  String get _timer =>
      '${_seconds ~/ 60}:${(_seconds % 60).toString().padLeft(2, '0')}';

  String get _title => switch (_phase) {
    _Phase.consent => 'Call support',
    _Phase.calling => 'Calling support',
    _Phase.connected => 'Support',
    _Phase.refused => 'Could not call',
    _Phase.ended => 'Call ended',
  };

  String get _line => switch (_phase) {
    _Phase.consent =>
      'Calls with support are recorded for quality and training. When someone '
          'picks up you will hear a short notice that the call is being recorded.',
    _Phase.calling => 'Waiting for someone to pick up',
    _Phase.connected => _timer,
    _Phase.ended => 'Thank you for calling',
    _Phase.refused => switch (_refusal) {
      CallRefusal.needsAgent =>
        _asked
            ? 'We asked the team to join your chat. You can call as soon as someone is on it.'
            : 'No one from the team is on your chat yet. Ask for a person and you can call when they join.',
      CallRefusal.minutesUsedUp =>
        'Phone support is not available right now. Send us a message and we will reply.',
      CallRefusal.notRecordable =>
        'Calls are recorded, and recording is not available at the moment. Send us a message instead.',
      CallRefusal.noChat => 'Send us a message first, then you can call.',
      CallRefusal.busy => 'You are already on a call with support.',
      _ => 'We could not reach support. Check your connection and try again.',
    },
  };

  Widget _round(
    IconData icon,
    String tip,
    VoidCallback tap, {
    bool on = false,
  }) => Tooltip(
    message: tip,
    child: Material(
      color: on ? Colors.white : const Color(0x33FFFFFF),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: tap,
        child: SizedBox(
          width: 62,
          height: 62,
          child: Icon(icon, color: on ? Colors.black : Colors.white),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final live = _phase == _Phase.calling || _phase == _Phase.connected;
    return Scaffold(
      backgroundColor: const Color(0xFF0E1014),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 32),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  tooltip: 'Close',
                  onPressed: _end,
                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                ),
              ),
              const Spacer(),
              CircleAvatar(
                radius: 52,
                backgroundColor: accent.withValues(alpha: 0.9),
                child: const Icon(
                  Icons.support_agent_rounded,
                  size: 52,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 22),
              Text(
                _title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _line,
                key: const Key('call-line'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xCCFFFFFF),
                  fontSize: 15.5,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 18),
              if (_phase != _Phase.refused)
                Container(
                  key: const Key('call-recorded'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0x33E5484D),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.fiber_manual_record,
                        size: 12,
                        color: Color(0xFFFF6B6B),
                      ),
                      SizedBox(width: 6),
                      Text(
                        'This call is recorded',
                        style: TextStyle(color: Colors.white, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              if (_teamHand) ...[
                const SizedBox(height: 14),
                Container(
                  key: const Key('call-team-hand'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0x33F5A524),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    '\u270B Support raised a hand',
                    style: TextStyle(color: Colors.white, fontSize: 14),
                  ),
                ),
              ],
              const Spacer(),
              if (live)
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    _round(
                      _muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                      _muted ? 'Unmute' : 'Mute',
                      () {
                        _call?.mute(!_muted);
                        setState(() => _muted = !_muted);
                      },
                      on: _muted,
                    ),
                    _round(
                      Icons.back_hand_rounded,
                      _handUp ? 'Lower hand' : 'Raise hand',
                      () {
                        unawaited(_call?.raiseHand(!_handUp));
                        setState(() => _handUp = !_handUp);
                      },
                      on: _handUp,
                    ),
                    Tooltip(
                      message: 'End call',
                      child: Material(
                        color: const Color(0xFFE5484D),
                        shape: const CircleBorder(),
                        child: InkWell(
                          key: const Key('call-end'),
                          customBorder: const CircleBorder(),
                          onTap: _end,
                          child: const SizedBox(
                            width: 74,
                            height: 74,
                            child: Icon(
                              Icons.call_end_rounded,
                              color: Colors.white,
                              size: 32,
                            ),
                          ),
                        ),
                      ),
                    ),
                    _round(
                      Icons.volume_up_rounded,
                      _speaker ? 'Earpiece' : 'Speaker',
                      () {
                        unawaited(_call?.setSpeaker(!_speaker));
                        setState(() => _speaker = !_speaker);
                      },
                      on: _speaker,
                    ),
                  ],
                ),
              if (_phase == _Phase.consent)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const Key('call-start'),
                    onPressed: _begin,
                    icon: const Icon(Icons.call_rounded),
                    label: const Text('Call, I understand it is recorded'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
                    ),
                  ),
                ),
              if (_phase == _Phase.refused) ...[
                if (_refusal == CallRefusal.needsAgent && !_asked)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      key: const Key('call-ask-person'),
                      onPressed: _askForPerson,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(54),
                      ),
                      child: const Text('Talk to a person'),
                    ),
                  ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('Back to chat'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
