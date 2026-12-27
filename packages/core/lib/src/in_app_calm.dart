import 'dart:convert';

import 'clock.dart';
import 'storage.dart';

const _failed = {'payment.failed', 'payment_failed', 'checkout.payment_failed'};
const _paid = {
  'payment.succeeded',
  'payment.completed',
  'payment_succeeded',
  'checkout.completed',
};
const _day = Duration(hours: 24);

/// Keeps to the console's attention limits on the device, also offline: the
/// daily pop-up limit, screens where nothing shows, and promotions held after
/// a failed payment.
class InAppCalm {
  InAppCalm(this._store, this._clock);

  static const key = 'ft_engage.in_app.calm';

  final KeyValueStore _store;
  final Clock _clock;

  int? _cap;
  Duration? _hold;
  Set<String> _marked = {};
  Set<String> appScreens = {};
  String? screen;
  List<DateTime> _popups = [];
  DateTime? _failedAt;

  bool get sensitive =>
      screen != null &&
      (_marked.contains(screen) || appScreens.contains(screen));

  bool get held {
    final hold = _hold;
    final at = _failedAt;
    return hold != null && at != null && _clock.now().difference(at) < hold;
  }

  bool get _full {
    final cap = _cap;
    if (cap == null) return false;
    final since = _clock.now().subtract(_day);
    return _popups.where((t) => t.isAfter(since)).length >= cap;
  }

  bool allowsPopup({required bool essential}) =>
      !sensitive && (essential || (!held && !_full));

  bool allowsSlot({required bool essential}) =>
      !sensitive && (essential || !held);

  /// The rules that came with the feed. A feed without them lifts them.
  void read(String? feed) {
    Object? raw;
    try {
      raw = (jsonDecode(feed ?? '{}') as Map<String, dynamic>)['calm'];
    } on Object {
      raw = null;
    }
    final rules = raw is Map<String, dynamic> ? raw : const <String, dynamic>{};
    final cap = rules['popupDailyCap'];
    final hours = rules['paymentHoldHours'];
    final screens = rules['sensitiveScreens'];
    _cap = cap is int && cap > 0 ? cap : null;
    _hold = hours is int && hours > 0 ? Duration(hours: hours) : null;
    _marked = screens is List ? screens.whereType<String>().toSet() : {};
  }

  Future<void> load() async {
    try {
      final j =
          jsonDecode(await _store.read(key) ?? '{}') as Map<String, dynamic>;
      _popups = [
        for (final t in j['popups'] as List<dynamic>? ?? const <dynamic>[])
          DateTime.parse(t as String),
      ];
      _failedAt = DateTime.tryParse(j['failedAt'] as String? ?? '');
    } on Object {
      _popups = [];
      _failedAt = null;
    }
  }

  /// True when [event] started or ended a hold.
  Future<bool> note(String event) async {
    if (_failed.contains(event)) {
      await paymentFailed();
      return true;
    }
    if (!_paid.contains(event) || _failedAt == null) return false;
    _failedAt = null;
    await _save();
    return true;
  }

  Future<void> paymentFailed() async {
    _failedAt = _clock.now();
    await _save();
  }

  Future<void> popupShown() async {
    final now = _clock.now();
    _popups = [
      ..._popups.where((t) => t.isAfter(now.subtract(_day))),
      now,
    ];
    await _save();
  }

  Future<void> forget() async {
    read(null);
    _popups = [];
    _failedAt = null;
    await _store.delete(key);
  }

  Future<void> _save() => _store.write(
    key,
    jsonEncode({
      'popups': [for (final t in _popups) t.toUtc().toIso8601String()],
      'failedAt': _failedAt?.toUtc().toIso8601String(),
    }),
  );
}
