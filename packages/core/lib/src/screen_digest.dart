import 'edge_ai.dart';
import 'screen_text.dart';

String? _hidden(String value, int max, bool strict) =>
    shownText(value, max: max, strict: strict);

/// A form field as the person sees it. The value is never kept, only
/// whether something was typed and the error shown under it.
class ScreenField {
  const ScreenField({required this.label, required this.filled, this.error});

  final String label;
  final bool filled;
  final String? error;
}

/// An error the person can see: under a field, in a dialog, a snack bar or
/// a banner.
class ScreenError {
  const ScreenError({required this.where, required this.message, this.field});

  final String where;
  final String message;
  final String? field;

  String get key => '$where|${field ?? ''}|$message';
}

/// What is on the screen right now, in words: the title, visible text,
/// buttons, fields and errors. Built by the platform SDK and already masked.
class ScreenDigest {
  ScreenDigest({
    this.title,
    List<String> texts = const [],
    List<String> buttons = const [],
    List<ScreenField> fields = const [],
    List<ScreenError> errors = const [],
    this.images = 0,
    this.listItems = 0,
    this.dialog,
    this.strict = false,
  }) : texts = _clean(texts, 24, strict),
       buttons = _clean(buttons, 16, strict),
       fields = [
         for (final f in fields.take(16))
           ScreenField(
             label: _hidden(f.label, 60, strict) ?? 'Field',
             filled: f.filled,
             error: f.error == null ? null : _hidden(f.error!, 120, strict),
           ),
       ],
       errors = [
         for (final e in errors.take(8))
           if (_hidden(e.message, 120, strict) case final message?)
             ScreenError(
               where: e.where,
               message: message,
               field: e.field == null ? null : _hidden(e.field!, 60, strict),
             ),
       ];

  final String? title;
  final List<String> texts;
  final List<String> buttons;
  final List<ScreenField> fields;
  final List<ScreenError> errors;
  final int images;
  final int listItems;
  final String? dialog;

  final bool strict;

  static List<String> _clean(List<String> items, int cap, bool strict) {
    final seen = <String>{};
    final out = <String>[];
    for (final raw in items) {
      final text = _hidden(raw, 60, strict);
      if (text == null || !seen.add(text)) continue;
      out.add(text);
      if (out.length >= cap) break;
    }
    return out;
  }

  static String? _join(Iterable<String> parts) {
    final buffer = StringBuffer();
    for (final p in parts) {
      final next = buffer.isEmpty ? p : ' | $p';
      if (buffer.length + next.length > 256) break;
      buffer.write(next);
    }
    return buffer.isEmpty ? null : hideNames(buffer.toString());
  }

  String _field(ScreenField f) {
    final state = f.filled ? 'filled' : 'empty';
    return f.error == null
        ? '${f.label} ($state)'
        : '${f.label} ($state, error)';
  }

  /// Event properties for `screen.changed`, each at most 256 characters.
  Map<String, Object?> toProps() => {
    'title': ?(title == null ? null : _hidden(title!, 120, strict)),
    'texts': ?_join(texts),
    'buttons': ?_join(buttons),
    'fields': ?_join(fields.map(_field)),
    'errors': ?_join(errors.map((e) => e.message)),
    'dialog': ?(dialog == null ? null : _hidden(dialog!, 120, strict)),
    'text_count': texts.length,
    'button_count': buttons.length,
    'field_count': fields.length,
    'error_count': errors.length,
    'image_count': images,
    'list_items': listItems,
  };

  /// Changes when the screen meaningfully changes: a new title, buttons,
  /// fields being filled, errors or a dialog. Ticking clocks and counters in
  /// the body text do not count.
  String get fingerprint => [
    title ?? '',
    buttons.join(','),
    fields.map(_field).join(','),
    errors.map((e) => e.key).join(','),
    dialog ?? '',
    texts.take(4).join(','),
  ].join('#');

  bool get isEmpty =>
      title == null &&
      dialog == null &&
      errors.isEmpty &&
      texts.isEmpty &&
      buttons.isEmpty &&
      fields.isEmpty;
}
