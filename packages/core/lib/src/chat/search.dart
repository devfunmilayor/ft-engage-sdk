import 'chat_models.dart';

RegExp _needle(String query) =>
    RegExp(RegExp.escape(query.trim()), caseSensitive: false);

/// The messages of an open chat that hold [query], in their words or a file's name.
/// Deleted messages and system lines are never matched.
List<ChatMessage> searchMessages(List<ChatMessage> messages, String query) {
  if (query.trim().isEmpty) return messages;
  final needle = _needle(query);
  return [
    for (final m in messages)
      if (!m.deleted &&
          !m.isSystem &&
          (needle.hasMatch(m.body) ||
              needle.hasMatch(m.attachment?.name ?? '')))
        m,
  ];
}

/// Where [query] appears in [text], as start and end pairs.
List<(int, int)> matchRanges(String text, String query) => query.trim().isEmpty
    ? const []
    : [for (final m in _needle(query).allMatches(text)) (m.start, m.end)];
