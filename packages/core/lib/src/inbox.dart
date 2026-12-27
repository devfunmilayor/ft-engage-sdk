import 'in_app_font.dart';

/// A button on an inbox card.
class InboxButton {
  const InboxButton({required this.label, this.link});

  final String label;
  final String? link;
}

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
    this.titleFont,
    this.bodyFont,
    this.buttons = const [],
    this.category,
    this.pinned = false,
    this.expiresAt,
  });

  final String id;
  final String title;
  final String body;
  final String? imageUrl;
  final String? deepLink;
  final DateTime? createdAt;
  final bool read;

  /// How the campaign asked for the title and text to be set, when it did.
  /// `EngageInbox` draws them; your own inbox screen can too.
  final InAppFont? titleFont;
  final InAppFont? bodyFont;

  /// Up to two, each with where it goes.
  final List<InboxButton> buttons;
  final String? category;

  /// Kept at the top of the inbox. The messages already come in that order.
  final bool pinned;

  /// Set when the campaign chose how long the message stays.
  final DateTime? expiresAt;

  InboxMessage copyWith({bool? read, String? deepLink}) => InboxMessage(
    id: id,
    title: title,
    body: body,
    read: read ?? this.read,
    imageUrl: imageUrl,
    deepLink: deepLink ?? this.deepLink,
    createdAt: createdAt,
    titleFont: titleFont,
    bodyFont: bodyFont,
    buttons: buttons,
    category: category,
    pinned: pinned,
    expiresAt: expiresAt,
  );
}

/// The App Inbox: messages from inbox campaigns, newest first.
class Inbox {
  static List<InboxButton> _buttons(Object? json) => [
    for (final b in json is List ? json : const [])
      if (b is Map && b['label'] is String && b['label'] != '')
        InboxButton(
          label: b['label'] as String,
          link: b['link'] is String && b['link'] != ''
              ? b['link'] as String
              : null,
        ),
  ].take(2).toList();

  static Object? _part(Object? style, String key) =>
      style is Map ? style[key] : null;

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
            titleFont: InAppFont.parse(_part(m['style'], 'title')),
            bodyFont: InAppFont.parse(_part(m['style'], 'body')),
            buttons: _buttons(m['buttons']),
            category: text(m['category']),
            pinned: m['pinned'] == true,
            expiresAt: DateTime.tryParse('${m['expiresAt']}'),
          ),
    ]);
  }
}
