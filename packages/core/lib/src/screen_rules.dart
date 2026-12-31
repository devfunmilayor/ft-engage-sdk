import 'dart:convert';

import 'storage.dart';
import 'transport.dart';

class ScreenRules {
  ScreenRules({bool? strict}) : _strict = strict;

  static const storageKey = 'ft_engage.privacy.strict';
  static const path = '/v1/sdk/settings';
  static const retryAfter = Duration(seconds: 30);
  static const refreshAfter = Duration(hours: 1);

  bool? _strict;
  DateTime? _asked;
  bool _asking = false;
  bool _missing = false;

  bool get known => _strict != null;
  bool get strict => _strict ?? true;

  static bool? read(String body) {
    try {
      final reply = jsonDecode(body);
      final value = reply is Map ? reply['strictMasking'] : null;
      return value is bool ? value : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> load(KeyValueStore store) async {
    final kept = await store.read(storageKey);
    if (kept != null) _strict = kept != 'off';
  }

  Future<void> refresh(
    DateTime now,
    KeyValueStore store,
    Future<TransportResponse> Function() ask,
  ) async {
    final asked = _asked;
    final wait = known ? refreshAfter : retryAfter;
    if (_asking || _missing) return;
    if (asked != null && now.difference(asked) < wait) return;
    _asking = true;
    _asked = now;
    try {
      final response = await ask();
      _missing = response.status == 404;
      final value = response.status == 200 ? read(response.body) : null;
      if (value == null) return;
      _strict = value;
      await store.write(storageKey, value ? 'on' : 'off');
    } on Object {
      return;
    } finally {
      _asking = false;
    }
  }
}
