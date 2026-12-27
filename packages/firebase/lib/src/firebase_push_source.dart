import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:ft_engage_flutter/ft_engage_flutter.dart';

import 'messaging_gateway.dart';

const _minTokenLength = 20;

const _retryDelays = [1, 2, 5, 10, 30, 60];

class FirebasePushSource
    implements PushSource, PushChanges, PushPermission, PushReceipts {
  FirebasePushSource({MessagingGateway? gateway, String? vapidKey})
    : _gateway = gateway ?? FirebaseMessagingGateway(vapidKey: vapidKey);

  final MessagingGateway _gateway;
  StreamSubscription<String>? _refreshes;
  Timer? _retry;
  int _attempts = 0;

  late final StreamController<void> _changes = StreamController<void>.broadcast(
    onListen: () => _refreshes = _gateway.tokenRefreshes.listen(
      (_) => _changes.add(null),
      onError: _changes.addError,
    ),
    onCancel: () {
      _stopRetrying();
      unawaited(_refreshes?.cancel());
      _refreshes = null;
    },
  );

  @override
  Stream<Map<String, Object?>> get received =>
      FirebaseMessaging.onMessage.map((message) => message.data);

  @override
  Stream<Map<String, Object?>> get opened =>
      FirebaseMessaging.onMessageOpenedApp.map((message) => message.data);

  @override
  Future<PushState> read() => _state(_gateway.permission);

  @override
  Future<PushState> request() => _state(_gateway.requestPermission);

  /// Fires on every new token, and when a token that could not be read at
  /// first (on iOS, before the APNs token arrives) becomes available.
  @override
  Stream<void> get changes => _changes.stream;

  Future<PushState> _state(Future<GatewayPermission> Function() ask) async {
    final GatewayPermission permission;
    try {
      permission = await ask();
    } on Object {
      return PushState.unknown;
    }
    switch (permission) {
      case GatewayPermission.denied:
        _stopRetrying();
        return const PushState(status: 'denied');
      case GatewayPermission.notDetermined:
        _stopRetrying();
        return PushState.unknown;
      case GatewayPermission.granted:
        final token = await _token();
        if (token == null) {
          _scheduleRetry();
        } else {
          _stopRetrying();
        }
        return PushState(status: 'granted', token: token);
    }
  }

  void _scheduleRetry() {
    if (_retry != null || !_changes.hasListener) return;
    final step = _attempts < _retryDelays.length
        ? _attempts
        : _retryDelays.length - 1;
    _attempts += 1;
    _retry = Timer(Duration(seconds: _retryDelays[step]), () async {
      final token = await _token();
      _retry = null;
      if (!_changes.hasListener) return;
      if (token == null) {
        _scheduleRetry();
      } else {
        _attempts = 0;
        _changes.add(null);
      }
    });
  }

  void _stopRetrying() {
    _retry?.cancel();
    _retry = null;
    _attempts = 0;
  }

  Future<String?> _token() async {
    try {
      final token = await _gateway.token();
      return token != null && token.length >= _minTokenLength ? token : null;
    } on Object {
      return null;
    }
  }
}
