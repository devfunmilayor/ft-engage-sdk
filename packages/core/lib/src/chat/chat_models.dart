int _i(Object? v) => (v as num?)?.toInt() ?? 0;

/// A picture, voice note or PDF. [key] is empty while it is still uploading.
class ChatAttachment {
  const ChatAttachment({
    required this.key,
    required this.mime,
    this.size = 0,
    this.w,
    this.h,
    this.durationMs,
    this.waveform = const [],
    this.thumb,
    this.name,
  });

  factory ChatAttachment.fromJson(Map<String, dynamic> j) => ChatAttachment(
    key: j['key'] as String? ?? '',
    mime: j['mime'] as String? ?? '',
    size: _i(j['size']),
    w: (j['w'] as num?)?.toInt(),
    h: (j['h'] as num?)?.toInt(),
    durationMs: (j['durationMs'] as num?)?.toInt(),
    waveform: [for (final v in j['waveform'] as List? ?? const []) _i(v)],
    thumb: j['thumb'] as String?,
    name: j['name'] as String?,
  );

  final String key;
  final String mime;
  final int size;
  final int? w;
  final int? h;
  final int? durationMs;
  final List<int> waveform;
  final String? thumb;
  final String? name;

  Map<String, Object?> toJson() => {
    'key': key,
    'mime': mime,
    'size': size,
    'w': ?w,
    'h': ?h,
    'durationMs': ?durationMs,
    if (waveform.isNotEmpty) 'waveform': waveform,
    'thumb': ?thumb,
    'name': ?name,
  };
}

/// What a system line is about, so each side can word it for itself.
class ChatMeta {
  const ChatMeta({required this.event, this.by, this.name, this.rating});

  factory ChatMeta.fromJson(Map<String, dynamic> j) => ChatMeta(
    event: j['event'] as String,
    by: j['by'] as String?,
    name: j['name'] as String?,
    rating: (j['rating'] as num?)?.toInt(),
  );

  final String event;
  final String? by;
  final String? name;
  final int? rating;

  Map<String, Object?> toJson() => {
    'event': event,
    'by': ?by,
    'name': ?name,
    'rating': ?rating,
  };
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.seq,
    required this.kind,
    required this.author,
    required this.body,
    required this.at,
    this.authorName,
    this.replyTo,
    this.attachment,
    this.masked = false,
    this.deleted = false,
    this.meta,
    this.clientId,
    this.pending = false,
    this.failed = false,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
    id: j['id'] as String,
    seq: _i(j['seq']),
    kind: j['kind'] as String? ?? 'text',
    author: j['author'] as String,
    authorName: j['authorName'] as String?,
    body: j['body'] as String? ?? '',
    replyTo: j['replyTo'] as String?,
    attachment: j['attachment'] is Map
        ? ChatAttachment.fromJson(
            (j['attachment'] as Map).cast<String, dynamic>(),
          )
        : null,
    masked: j['masked'] == true,
    deleted: j['deleted'] == true,
    meta: j['meta'] is Map
        ? ChatMeta.fromJson((j['meta'] as Map).cast<String, dynamic>())
        : null,
    clientId: j['clientId'] as String?,
    at: DateTime.parse(j['at'] as String),
  );

  final String id;
  final int seq;
  final String kind;
  final String author;
  final String? authorName;
  final String body;
  final String? replyTo;
  final ChatAttachment? attachment;
  final bool masked;
  final bool deleted;
  final ChatMeta? meta;
  final String? clientId;
  final DateTime at;

  /// Not on the server yet: queued while offline, or uploading.
  final bool pending;

  /// The last try failed; it is retried automatically.
  final bool failed;

  bool get mine => author == 'customer';
  bool get isSystem => kind == 'system' || kind == 'rating';

  Map<String, Object?> toJson() => {
    'id': id,
    'seq': seq,
    'kind': kind,
    'author': author,
    'authorName': authorName,
    'body': body,
    'replyTo': replyTo,
    'attachment': attachment?.toJson(),
    'masked': masked,
    'deleted': deleted,
    'meta': meta?.toJson(),
    'clientId': clientId,
    'at': at.toIso8601String(),
  };
}

class ChatConversation {
  const ChatConversation({
    required this.id,
    required this.state,
    this.agentName,
    this.lastSeq = 0,
    this.customerReadSeq = 0,
    this.agentReadSeq = 0,
    this.customerDeliveredSeq = 0,
    this.endedBy,
    this.rating,
    this.callId,
    this.callStatus,
    this.callStartedBy,
  });

  factory ChatConversation.fromJson(Map<String, dynamic> j) {
    final call = j['call'] is Map
        ? (j['call'] as Map).cast<String, dynamic>()
        : null;
    return ChatConversation(
      id: j['id'] as String,
      state: j['state'] as String? ?? 'bot',
      agentName: j['agentName'] as String?,
      lastSeq: _i(j['lastSeq']),
      customerReadSeq: _i(j['customerReadSeq']),
      agentReadSeq: _i(j['agentReadSeq']),
      customerDeliveredSeq: _i(j['customerDeliveredSeq']),
      endedBy: j['endedBy'] as String?,
      rating: (j['rating'] as num?)?.toInt(),
      callId: call?['id'] as String?,
      callStatus: call?['status'] as String?,
      callStartedBy: call?['startedBy'] as String?,
    );
  }

  /// bot, queued, agent or ended. An ended chat is locked.
  final String state;
  final String id;
  final String? agentName;
  final int lastSeq;
  final int customerReadSeq;
  final int agentReadSeq;
  final int customerDeliveredSeq;
  final String? endedBy;
  final int? rating;
  final String? callId;
  final String? callStatus;
  final String? callStartedBy;

  bool get ended => state == 'ended';

  ChatConversation copyWith({
    int? lastSeq,
    int? customerReadSeq,
    int? agentReadSeq,
    int? customerDeliveredSeq,
  }) => ChatConversation(
    id: id,
    state: state,
    agentName: agentName,
    lastSeq: lastSeq ?? this.lastSeq,
    customerReadSeq: customerReadSeq ?? this.customerReadSeq,
    agentReadSeq: agentReadSeq ?? this.agentReadSeq,
    customerDeliveredSeq: customerDeliveredSeq ?? this.customerDeliveredSeq,
    endedBy: endedBy,
    rating: rating,
    callId: callId,
    callStatus: callStatus,
    callStartedBy: callStartedBy,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'state': state,
    'agentName': agentName,
    'lastSeq': lastSeq,
    'customerReadSeq': customerReadSeq,
    'agentReadSeq': agentReadSeq,
    'customerDeliveredSeq': customerDeliveredSeq,
    'endedBy': endedBy,
    'rating': rating,
  };
}

class ChatTheme {
  const ChatTheme({
    this.accent,
    this.teamName,
    this.avatarUrl,
    this.greeting = 'Hi! How can we help?',
  });

  factory ChatTheme.fromJson(Map<String, dynamic> j) => ChatTheme(
    accent: j['accent'] as String?,
    teamName: j['teamName'] as String?,
    avatarUrl: j['avatarUrl'] as String?,
    greeting: j['greeting'] as String? ?? 'Hi! How can we help?',
  );

  final String? accent;
  final String? teamName;
  final String? avatarUrl;
  final String greeting;

  Map<String, Object?> toJson() => {
    'accent': accent,
    'teamName': teamName,
    'avatarUrl': avatarUrl,
    'greeting': greeting,
  };
}

/// Everything a chat screen draws. [status]: loading, ready, paused (trial over, unpaid), off, or offline (the cached
/// chat still shows and messages queue).
class ChatSnapshot {
  const ChatSnapshot({
    this.status = 'loading',
    this.theme = const ChatTheme(),
    this.dataSaver = false,
    this.blockScreenshots = false,
    this.conversation,
    this.messages = const [],
    this.earlier = const [],
    this.agentTyping,
    this.hasOlder = false,
    this.error,
    this.screen,
    this.screenAskedBy,
    this.point,
  });

  final String status;
  final ChatTheme theme;
  final bool dataSaver;
  final bool blockScreenshots;
  final ChatConversation? conversation;
  final List<ChatMessage> messages;
  final List<ChatConversation> earlier;
  final String? agentTyping;
  final bool hasOlder;
  final String? error;

  /// Screen sharing: `asked` (the team asked to see this app's screen; show the consent sheet) or `on` (sharing).
  final String? screen;

  /// Who asked to see the screen.
  final String? screenAskedBy;

  /// Where the team last pointed on the shared screen, as fractions of its width and height, and when.
  final ({double x, double y, DateTime at})? point;

  ChatMessage? byId(String? id) {
    if (id == null) return null;
    for (final m in messages) {
      if (m.id == id) return m;
    }
    return null;
  }

  ChatSnapshot copyWith({
    String? status,
    ChatTheme? theme,
    bool? dataSaver,
    bool? blockScreenshots,
    ChatConversation? Function()? conversation,
    List<ChatMessage>? messages,
    List<ChatConversation>? earlier,
    String? Function()? agentTyping,
    bool? hasOlder,
    String? Function()? error,
    String? Function()? screen,
    String? Function()? screenAskedBy,
    ({double x, double y, DateTime at})? Function()? point,
  }) => ChatSnapshot(
    status: status ?? this.status,
    theme: theme ?? this.theme,
    dataSaver: dataSaver ?? this.dataSaver,
    blockScreenshots: blockScreenshots ?? this.blockScreenshots,
    conversation: conversation == null ? this.conversation : conversation(),
    messages: messages ?? this.messages,
    earlier: earlier ?? this.earlier,
    agentTyping: agentTyping == null ? this.agentTyping : agentTyping(),
    hasOlder: hasOlder ?? this.hasOlder,
    error: error == null ? this.error : error(),
    screen: screen == null ? this.screen : screen(),
    screenAskedBy: screenAskedBy == null ? this.screenAskedBy : screenAskedBy(),
    point: point == null ? this.point : point(),
  );
}

/// Merges by id, swapping a pending copy for the stored one with the same clientId; stored first, by seq.
List<ChatMessage> mergeChatMessages(List<ChatMessage> a, List<ChatMessage> b) {
  final stored = <String, ChatMessage>{};
  final pending = <String, ChatMessage>{};
  for (final m in [...a, ...b]) {
    if (m.pending) {
      if (m.clientId != null) pending[m.clientId!] = m;
    } else {
      stored[m.id] = m;
    }
  }
  for (final m in stored.values) {
    if (m.clientId != null) pending.remove(m.clientId);
  }
  final out = stored.values.toList()..sort((x, y) => x.seq.compareTo(y.seq));
  final waiting = pending.values.toList()..sort((x, y) => x.at.compareTo(y.at));
  return [...out, ...waiting];
}
