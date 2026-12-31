import 'package:ft_engage_core/ft_engage_core.dart';

class ChatRowData {
  const ChatRowData({
    required this.id,
    required this.title,
    required this.line,
    required this.at,
    this.agentName,
    this.avatarUrl,
    this.online,
    this.unread = 0,
    this.ended = false,
    this.assistant = false,
  });

  final String id;
  final String title;
  final String line;
  final DateTime? at;
  final String? agentName;
  final String? avatarUrl;
  final bool? online;
  final int unread;
  final bool ended;
  final bool assistant;
}

String _preview(String kind, String text, bool deleted) => deleted
    ? 'Deleted message'
    : switch (kind) {
        'image' => text.isEmpty ? 'Photo' : 'Photo: $text',
        'voice' => 'Voice note',
        'file' => text.isEmpty ? 'Document' : text,
        _ => text,
      };

ChatRowData rowOfHistory(HistoryItem h) {
  final last = h.lastMessage;
  final body = last == null
      ? ''
      : _preview(last.kind, last.preview, last.deleted);
  final first = h.agentName?.split(' ').first;
  return ChatRowData(
    id: h.id,
    title: h.title ?? h.agentName ?? 'Ask anything',
    line: switch (last?.author) {
      'customer' => 'You: $body',
      'agent' when first != null => '$first: $body',
      _ => body,
    },
    at: h.lastMessageAt,
    agentName: h.agentName,
    avatarUrl: h.agentAvatarUrl,
    online: h.agentOnline,
    unread: h.unread,
    ended: h.ended,
    assistant: h.state == 'bot',
  );
}

List<ChatRowData> rowsFromChat(ChatSnapshot s) => [
  for (final c in [?s.conversation, ...s.earlier])
    ChatRowData(
      id: c.id,
      title: c.agentName ?? 'Ask anything',
      line: c.id == s.conversation?.id && s.messages.isNotEmpty
          ? _preview(
              s.messages.last.kind,
              s.messages.last.body,
              s.messages.last.deleted,
            )
          : (c.ended ? 'Chat ended' : 'Open chat'),
      at: c.id == s.conversation?.id && s.messages.isNotEmpty
          ? s.messages.last.at
          : null,
      agentName: c.agentName,
      avatarUrl: c.agentAvatarUrl,
      ended: c.ended,
      assistant: c.state == 'bot',
    ),
];

enum ChatFilter { all, unread, open, resolved }

bool matches(ChatRowData r, ChatFilter f) => switch (f) {
  ChatFilter.all => true,
  ChatFilter.unread => r.unread > 0,
  ChatFilter.open => !r.ended,
  ChatFilter.resolved => r.ended,
};

(String, int, int) snippet(String line, String query) {
  if (query.isEmpty) return (line, 0, 0);
  final at = line.toLowerCase().indexOf(query.toLowerCase());
  if (at < 0) return (line, 0, 0);
  final from = at > 18 ? at - 12 : 0;
  final text = from == 0 ? line : '...${line.substring(from)}';
  final start = from == 0 ? at : at - from + 3;
  return (text, start, start + query.length);
}
