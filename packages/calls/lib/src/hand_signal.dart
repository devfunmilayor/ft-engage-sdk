import 'dart:async';
import 'dart:convert';

/// The raised hand on a call: this side's and the other side's, carried as a `hand` signal.
class HandSignal {
  HandSignal(this._send);

  final Future<void> Function(String kind, String data) _send;
  final _team = StreamController<bool>.broadcast();
  bool _up = false;

  /// True while this side has a hand raised.
  bool get up => _up;

  /// True when the other side raises a hand, false when they lower it.
  Stream<bool> get team => _team.stream;

  Future<void> raise(bool up) {
    _up = up;
    return _send('hand', jsonEncode({'on': up}));
  }

  void heard(String data) {
    try {
      final v = jsonDecode(data);
      if (!_team.isClosed) _team.add(v is Map && v['on'] == true);
    } on FormatException {
      return;
    }
  }

  Future<void> close() => _team.close();
}
