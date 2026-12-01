import 'text_redactor.dart';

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
  }) : texts = _clean(texts, 24),
       buttons = _clean(buttons, 16),
       fields = [
         for (final f in fields.take(16))
           ScreenField(
             label: redactText(f.label, max: 60) ?? 'Field',
             filled: f.filled,
             error: f.error == null ? null : redactText(f.error!, max: 120),
           ),
       ],
       errors = [
         for (final e in errors.take(8))
           if (redactText(e.message, max: 120) case final message?)
             ScreenError(
               where: e.where,
               message: message,
               field: e.field == null ? null : redactText(e.field!, max: 60),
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

  static List<String> _clean(List<String> items, int cap) {
    final seen = <String>{};
    final out = <String>[];
    for (final raw in items) {
      final text = redactText(raw, max: 60);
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
    return buffer.isEmpty ? null : buffer.toString();
  }

  String _field(ScreenField f) {
    final state = f.filled ? 'filled' : 'empty';
    return f.error == null
        ? '${f.label} ($state)'
        : '${f.label} ($state, error)';
  }

  /// Event properties for `screen.changed`, each at most 256 characters.
  Map<String, Object?> toProps() => {
    'title': ?(title == null ? null : redactText(title!, max: 120)),
    'texts': ?_join(texts),
    'buttons': ?_join(buttons),
    'fields': ?_join(fields.map(_field)),
    'errors': ?_join(errors.map((e) => e.message)),
    'dialog': ?(dialog == null ? null : redactText(dialog!, max: 120)),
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
