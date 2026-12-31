import 'package:firebase_messaging/firebase_messaging.dart';

/// Where notification messages come from: the payload `data` of each one.
abstract interface class PushMessages {
  /// Messages that arrive while the app is in the foreground.
  Stream<Map<String, Object?>> get received;

  /// Messages whose notification the person tapped while the app was running
  /// in the background.
  Stream<Map<String, Object?>> get opened;

  /// The message whose notification launched the app, if any.
  Future<Map<String, Object?>?> launchedBy();
}

class FirebasePushMessages implements PushMessages {
  FirebasePushMessages({FirebaseMessaging? messaging}) : _messaging = messaging;

  final FirebaseMessaging? _messaging;

  @override
  Stream<Map<String, Object?>> get received =>
      FirebaseMessaging.onMessage.map((m) => m.data);

  @override
  Stream<Map<String, Object?>> get opened =>
      FirebaseMessaging.onMessageOpenedApp.map((m) => m.data);

  @override
  Future<Map<String, Object?>?> launchedBy() async =>
      (await (_messaging ?? FirebaseMessaging.instance).getInitialMessage())
          ?.data;
}
