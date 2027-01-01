import 'edge_ai.dart';
import 'text_redactor.dart';

final _frame = RegExp(r'^#\d+\s+(.+?)\s+\((.+?):(\d+)(?::\d+)?\)$');
final _skip = RegExp(
  r'^(dart:|package:flutter/|package:ft_engage|package:stack_trace/)',
);

String _shortPath(String uri) {
  final slash = uri.lastIndexOf('/');
  return slash < 0 ? uri : uri.substring(slash + 1);
}

List<String> _parts(String text) {
  final parts = <String>[];
  var rest = text;
  while (rest.length > 256 && parts.length < 2) {
    final space = rest.lastIndexOf(' ', 256);
    final cut = space > 0 ? space : 256;
    parts.add(rest.substring(0, cut));
    rest = rest.substring(cut).trimLeft();
  }
  parts.add(rest.length > 256 ? rest.substring(0, 256) : rest);
  return parts;
}

int _fnv(String text) {
  var hash = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash;
}

/// Turns an uncaught error into `app.error` properties: what kind of error,
/// its masked message, the app's own frames from the stack, a stable
/// signature for grouping and the trail of what the person did before it.
class ErrorReport {
  ErrorReport._(this.props, this.signature);

  factory ErrorReport.from(
    Object error,
    StackTrace? stack, {
    bool fatal = false,
    String? trail,
    String source = 'app',
  }) {
    final type = error.runtimeType.toString();
    final full = redactText(hideNames(error.toString()), max: 768) ?? type;
    final message = String.fromCharCodes(full.runes.take(200));
    final frames = <String>[];
    for (final line in (stack?.toString() ?? '').split('\n')) {
      final m = _frame.firstMatch(line.trim());
      if (m == null || _skip.hasMatch(m.group(2)!)) continue;
      frames.add('${m.group(1)} (${_shortPath(m.group(2)!)}:${m.group(3)})');
      if (frames.length == 5) break;
    }
    final signature = (_fnv(
      '$type@${frames.isEmpty ? message : frames.first}',
    )).toRadixString(16).padLeft(8, '0');
    var joined = frames.join(' < ');
    if (joined.length > 256) joined = joined.substring(0, 256);
    return ErrorReport._({
      'type': type.length > 120 ? type.substring(0, 120) : type,
      for (final (i, part) in _parts(full).indexed)
        i == 0 ? 'message' : 'message_${i + 1}': part,
      'fatal': fatal,
      'source': source,
      'signature': signature,
      'frames': ?(joined.isEmpty ? null : joined),
      'trail': ?trail,
    }, signature);
  }

  final Map<String, Object?> props;
  final String signature;
}
