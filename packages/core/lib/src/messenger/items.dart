import 'json.dart';

enum CallDirection { missed, dialled, received }

enum CallFilter { all, missed, received, dialled }

class CallItem {
  const CallItem({
    required this.id,
    required this.conversationId,
    required this.direction,
    required this.status,
    required this.startedAt,
    this.chatTitle,
    this.startedBy = 'agent',
    this.reason,
    this.answeredAt,
    this.seconds,
    this.agentName,
    this.agentAvatarUrl,
    this.seen = true,
  });

  factory CallItem.fromJson(Map<String, dynamic> j) => CallItem(
    id: j['id'] as String,
    conversationId: j['conversationId'] as String,
    direction: CallDirection.values.firstWhere(
      (d) => d.name == j['direction'],
      orElse: () => CallDirection.received,
    ),
    status: j['status'] as String? ?? 'ended',
    startedAt: asTime(j['startedAt']) ?? DateTime.fromMillisecondsSinceEpoch(0),
    chatTitle: asText(j['chatTitle']),
    startedBy: j['startedBy'] as String? ?? 'agent',
    reason: asText(j['reason']),
    answeredAt: asTime(j['answeredAt']),
    seconds: asInt(j['seconds']),
    agentName: asText(j['agentName']),
    agentAvatarUrl: asText(j['agentAvatarUrl']),
    seen: j['seen'] != false,
  );

  final String id;
  final String conversationId;
  final CallDirection direction;
  final String status;
  final DateTime startedAt;
  final String? chatTitle;
  final String startedBy;
  final String? reason;
  final DateTime? answeredAt;
  final int? seconds;
  final String? agentName;
  final String? agentAvatarUrl;
  final bool seen;
}

class ChatPreviewLine {
  const ChatPreviewLine({
    required this.author,
    required this.kind,
    required this.preview,
    this.deleted = false,
  });

  factory ChatPreviewLine.fromJson(Map<String, dynamic> j) => ChatPreviewLine(
    author: j['author'] as String? ?? 'system',
    kind: j['kind'] as String? ?? 'text',
    preview: j['preview'] as String? ?? '',
    deleted: j['deleted'] == true,
  );

  final String author;
  final String kind;
  final String preview;
  final bool deleted;
}

class HistoryItem {
  const HistoryItem({
    required this.id,
    required this.state,
    required this.lastMessageAt,
    this.title,
    this.agentName,
    this.agentAvatarUrl,
    this.agentOnline,
    this.lastMessage,
    this.unread = 0,
    this.rating,
    this.canReply = true,
    this.thisDevice = true,
  });

  factory HistoryItem.fromJson(Map<String, dynamic> j) => HistoryItem(
    id: j['id'] as String,
    state: j['state'] as String? ?? 'bot',
    lastMessageAt:
        asTime(j['lastMessageAt']) ??
        asTime(j['createdAt']) ??
        DateTime.fromMillisecondsSinceEpoch(0),
    title: asText(j['title']),
    agentName: asText(j['agentName']),
    agentAvatarUrl: asText(j['agentAvatarUrl']),
    agentOnline: j['agentOnline'] is bool ? j['agentOnline'] as bool : null,
    lastMessage: asMap(j['lastMessage']) == null
        ? null
        : ChatPreviewLine.fromJson(asMap(j['lastMessage'])!),
    unread: asInt(j['unread']) ?? 0,
    rating: asInt(j['rating']),
    canReply: j['canReply'] != false,
    thisDevice: j['thisDevice'] != false,
  );

  final String id;
  final String state;
  final DateTime lastMessageAt;
  final String? title;
  final String? agentName;
  final String? agentAvatarUrl;
  final bool? agentOnline;
  final ChatPreviewLine? lastMessage;
  final int unread;
  final int? rating;
  final bool canReply;
  final bool thisDevice;

  bool get ended => state == 'ended';

  HistoryItem get withoutPresence => agentOnline == null
      ? this
      : HistoryItem(
          id: id,
          state: state,
          lastMessageAt: lastMessageAt,
          title: title,
          agentName: agentName,
          agentAvatarUrl: agentAvatarUrl,
          lastMessage: lastMessage,
          unread: unread,
          rating: rating,
          canReply: canReply,
          thisDevice: thisDevice,
        );
}

class ActiveCall {
  const ActiveCall({
    required this.id,
    required this.conversationId,
    required this.status,
    required this.startedBy,
    this.agentName,
    this.agentAvatarUrl,
    this.ringUntil,
  });

  factory ActiveCall.fromJson(Map<String, dynamic> j) => ActiveCall(
    id: j['id'] as String,
    conversationId: j['conversationId'] as String,
    status: j['status'] as String? ?? 'ringing',
    startedBy: j['startedBy'] as String? ?? 'agent',
    agentName: asText(j['agentName']),
    agentAvatarUrl: asText(j['agentAvatarUrl']),
    ringUntil: asTime(j['ringUntil']),
  );

  final String id;
  final String conversationId;
  final String status;
  final String startedBy;
  final String? agentName;
  final String? agentAvatarUrl;
  final DateTime? ringUntil;

  bool get incoming => status == 'ringing' && startedBy == 'agent';
}

enum TicketStatus { open, pending, resolved, closed }

TicketStatus? _ticketStatus(Object? name) =>
    TicketStatus.values.where((s) => s.name == name).firstOrNull;

/// One step in how a ticket's status moved.
class TicketStep {
  const TicketStep({required this.at, required this.status, this.note});

  final DateTime at;
  final TicketStatus status;
  final String? note;
}

/// A ticket the team raised on one of this person's chats.
class TicketItem {
  const TicketItem({
    required this.id,
    required this.number,
    required this.subject,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.conversationId,
    this.dueAt,
    this.timeline = const [],
  });

  /// Null when a newer server sends a status this version cannot name.
  static TicketItem? fromJson(Map<String, dynamic> j) {
    final status = _ticketStatus(j['status']);
    final created = asTime(j['createdAt']);
    if (status == null || created == null || j['id'] is! String) return null;
    return TicketItem(
      id: j['id'] as String,
      number: asInt(j['number']) ?? 0,
      subject: asText(j['subject']) ?? 'Support request',
      status: status,
      createdAt: created,
      updatedAt: asTime(j['updatedAt']) ?? created,
      conversationId: asText(j['conversationId']),
      dueAt: asTime(j['dueAt']),
      timeline: [
        for (final e in asMaps(j['timeline']))
          if ((_ticketStatus(e['status']), asTime(e['at'])) case (
            final status?,
            final at?,
          ))
            TicketStep(at: at, status: status, note: asText(e['note'])),
      ],
    );
  }

  final String id;
  final int number;
  final String subject;
  final TicketStatus status;
  final String? conversationId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? dueAt;
  final List<TicketStep> timeline;
}
