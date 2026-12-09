import 'package:flutter/services.dart';

const _channel = MethodChannel('ft_engage/chat_capture');

/// Hears screenshots and screen recordings of the chat (iOS; Android 14+ and 15+) and can block them on Android.
class ChatCapture {
  ChatCapture(this.onEvent) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'captured' && call.arguments is String) {
        onEvent(call.arguments as String);
      }
    });
  }

  final void Function(String event) onEvent;

  Future<void> start({required bool block}) async {
    try {
      await _channel.invokeMethod<void>('start', {'block': block});
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
    _channel.setMethodCallHandler(null);
  }
}
