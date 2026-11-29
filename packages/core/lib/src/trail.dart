import 'text_redactor.dart';

/// The last few things the person did, attached to errors so a crash report
/// says what led up to it: "Top up > tap Continue > saw Enter an amount".
class Trail {
  Trail({this.size = 12});

  final int size;
  final List<String> _steps = [];

  void add(String step) {
    final clean = redactText(step, max: 60);
    if (clean == null) return;
    if (_steps.isNotEmpty && _steps.last == clean) return;
    _steps.add(clean);
    if (_steps.length > size) _steps.removeAt(0);
  }

  List<String> get steps => List.unmodifiable(_steps);

  String? describe() {
    if (_steps.isEmpty) return null;
    var out = '';
    for (final step in _steps.reversed) {
      final next = out.isEmpty ? step : '$step > $out';
      if (next.length > 256) break;
      out = next;
    }
    return out;
  }

  void clear() => _steps.clear();
}
