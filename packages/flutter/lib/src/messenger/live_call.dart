import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:ft_engage_core/ft_engage_core.dart';

class LiveCall extends ChangeNotifier {
  LiveCall._(
    this.data,
    this.call, {
    required this.name,
    required this.conversationId,
    this.avatarUrl,
    this.ringingId,
  }) {
    _sub = call.changes.listen(_on);
  }

  static final current = ValueNotifier<LiveCall?>(null);

  final EngageMessengerData data;
  final MessengerCall call;
  final String name;
  final String conversationId;
  final String? avatarUrl;
  final String? ringingId;
  final minimized = ValueNotifier(false);
  StreamSubscription<CallPhase>? _sub;
  Timer? _clock;
  int seconds = 0;
  bool answering = false;
  bool released = false;

  bool get incoming => ringingId != null && !answering;

  static LiveCall? create(
    EngageMessengerData data,
    CallAudioFactory? audio, {
    required String name,
    required String conversationId,
    String? avatarUrl,
    String? ringingId,
  }) {
    final socket = data.socket;
    if (audio == null || socket == null || current.value != null) return null;
    return current.value = LiveCall._(
      data,
      MessengerCall(data.api, socket, audio),
      name: name,
      conversationId: conversationId,
      avatarUrl: avatarUrl,
      ringingId: ringingId,
    );
  }

  Future<void> start() => call.start(conversationId);

  Future<void> answer() {
    answering = true;
    notifyListeners();
    return call.answer(ringingId!);
  }

  Future<void> decline() async {
    call.callId = ringingId;
    await call.end(action: 'decline');
    close();
  }

  Future<void> hangUp() async {
    await call.end();
    close();
  }

  void _on(CallPhase phase) {
    if (phase == CallPhase.connected) {
      _clock ??= Timer.periodic(const Duration(seconds: 1), (_) {
        seconds += 1;
        notifyListeners();
      });
    }
    if (phase == CallPhase.ended) close();
    notifyListeners();
  }

  void gone() {
    if (incoming) close();
  }

  void close() {
    if (current.value != this) return;
    current.value = null;
    _clock?.cancel();
    _sub?.cancel();
    unawaited(call.dispose());
    unawaited(data.reload());
    if (released) unawaited(data.dispose());
  }
}
