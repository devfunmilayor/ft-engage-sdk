/// One message in the App Inbox.
class InboxMessage {
  const InboxMessage({
    required this.id,
    required this.title,
    required this.body,
    required this.read,
    this.imageUrl,
    this.deepLink,
    this.createdAt,
  });

  final String id;
  final String title;
  final String body;
  final String? imageUrl;
  final String? deepLink;
  final DateTime? createdAt;
  final bool read;

  InboxMessage copyWith({bool? read}) => InboxMessage(
    id: id,
    title: title,
    body: body,
    read: read ?? this.read,
    imageUrl: imageUrl,
    deepLink: deepLink,
    createdAt: createdAt,
  );
}

/// The App Inbox: messages from inbox campaigns, newest first.
class Inbox {
  const Inbox(this.messages);

  final List<InboxMessage> messages;

  int get unread => messages.where((m) => !m.read).length;

  /// Reads the server's answer, keeping only well-formed messages.
  static Inbox fromJson(Object? json) {
    final raw = json is Map ? json['messages'] : null;
    String? text(Object? v) => v is String && v.isNotEmpty ? v : null;
    return Inbox([
      for (final m in raw is List ? raw : const [])
        if (m is Map && text(m['id']) != null && text(m['title']) != null)
          InboxMessage(
            id: m['id'] as String,
            title: m['title'] as String,
            body: m['body'] is String ? m['body'] as String : '',
            imageUrl: text(m['imageUrl']),
            deepLink: text(m['deepLink']),
            createdAt: DateTime.tryParse('${m['createdAt']}'),
            read: m['read'] == true,
          ),
    ]);
  }
}
