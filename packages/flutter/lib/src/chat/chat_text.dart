import 'package:ft_engage_core/ft_engage_core.dart';

const ratingFaces = ['😠', '😕', '😐', '🙂', '😍'];
const ratingWords = ['Very bad', 'Bad', 'Okay', 'Good', 'Loved it'];
const notoCodes = ['1f620', '1f615', '1f610', '1f642', '1f60d'];

/// System lines worded for the customer: "You ended the chat", "Ada joined the chat".
String systemText(ChatMessage m) {
  final meta = m.meta;
  final who = meta?.by == 'customer' ? 'You' : (meta?.name ?? 'The team');
  final r = ((meta?.rating ?? 3) - 1).clamp(0, 4);
  return switch (meta?.event) {
    'joined' => '${meta?.name ?? 'Someone from the team'} joined the chat',
    'ended' =>
      meta?.by == 'auto'
          ? 'This chat closed after 24 hours without messages'
          : '$who ended the chat',
    'screenshot' => '$who took a screenshot',
    'recording_started' => '$who started recording the screen',
    'recording_stopped' => '$who stopped recording the screen',
    'call' => callText(m),
    'rated' => 'You rated this chat ${ratingFaces[r]} ${ratingWords[r]}',
    _ => m.body,
  };
}

/// A call in the history: "You called · 1:30", "Support called · 0:45", or that nobody picked up.
String callText(ChatMessage m) {
  final meta = m.meta;
  final mine = meta?.by == 'customer';
  if (meta?.callStatus == 'missed') {
    return mine ? 'Call not answered' : 'Missed call from support';
  }
  final s = meta?.seconds ?? 0;
  final clock = '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  return '${mine ? 'You called' : 'Support called'} · $clock';
}

String authorOf(ChatMessage m) => switch (m.author) {
  'customer' => 'You',
  'bot' => 'AI assistant',
  'agent' => m.authorName ?? 'Team',
  _ => '',
};

String previewOf(ChatMessage m) => m.deleted
    ? 'Deleted message'
    : switch (m.kind) {
        'image' => m.body.isEmpty ? '📷 Photo' : '📷 ${m.body}',
        'voice' => '🎤 Voice note',
        'file' => '📄 ${m.attachment?.name ?? 'Document'}',
        _ => m.body,
      };

String clockOf(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

String durationOf(int ms) {
  final s = (ms / 1000).round();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// What the call card says, from the customer's side.
String callCardTitle(ChatMeta? meta) {
  if (meta?.callStatus != 'missed') return 'Voice call';
  if (meta?.callReason == 'declined') return 'Call declined';
  if (meta?.by != 'customer') return 'Missed call';
  return meta?.callReason == 'cancelled'
      ? 'Call cancelled'
      : 'Call not answered';
}

/// Only a call the customer did not get to is marked in the warning colour.
bool callCardMissed(ChatMeta? meta) =>
    meta?.callStatus == 'missed' &&
    meta?.by != 'customer' &&
    meta?.callReason != 'declined';
