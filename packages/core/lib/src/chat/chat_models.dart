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
  const ChatMeta({
    required this.event,
    this.by,
    this.name,
    this.avatarUrl,
    this.rating,
    this.seconds,
    this.callId,
    this.callStatus,
    this.callReason,
  });

  factory ChatMeta.fromJson(Map<String, dynamic> j) => ChatMeta(
    event: j['event'] as String,
    by: j['by'] as String?,
    name: j['name'] as String?,
    avatarUrl: j['avatarUrl'] as String?,
    rating: (j['rating'] as num?)?.toInt(),
    seconds: (j['seconds'] as num?)?.toInt(),
    callId: j['callId'] as String?,
    callStatus: j['callStatus'] as String?,
    callReason: j['callReason'] as String?,
  );

  final String event;
  final String? by;
  final String? name;

  /// The rep's photo, on "joined" lines.
  final String? avatarUrl;
  final int? rating;

  /// On "call" lines: how long it lasted, which call, and whether anyone answered.
  final int? seconds;
  final String? callId;
  final String? callStatus;
  final String? callReason;

  Map<String, Object?> toJson() => {
    'event': event,
    'by': ?by,
    'name': ?name,
    'avatarUrl': ?avatarUrl,
    'rating': ?rating,
    'seconds': ?seconds,
    'callId': ?callId,
    'callStatus': ?callStatus,
    'callReason': ?callReason,
  };
}

/// The reactions a message can take. The server refuses any other.
const chatReactions = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

/// One side's reaction to a message: `by` is `customer` or `agent`.
class ChatReaction {
  const ChatReaction({required this.emoji, required this.by});

  final String emoji;
  final String by;

  bool get mine => by == 'customer';

  Map<String, Object?> toJson() => {'emoji': emoji, 'by': by};

  static List<ChatReaction>? listFrom(Object? raw) => raw is! List
      ? null
      : [
          for (final r in raw)
            if (r is Map && r['emoji'] is String && r['by'] is String)
              ChatReaction(emoji: r['emoji'] as String, by: r['by'] as String),
        ];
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
    this.authorAvatarUrl,
    this.replyTo,
    this.attachment,
    this.masked = false,
    this.deleted = false,
    this.meta,
    this.clientId,
    this.pending = false,
    this.failed = false,
    this.reactions,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> j) => ChatMessage(
    id: j['id'] as String,
    seq: _i(j['seq']),
    kind: j['kind'] as String? ?? 'text',
    author: j['author'] as String,
    authorName: j['authorName'] as String?,
    authorAvatarUrl: j['authorAvatarUrl'] as String?,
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
    reactions: ChatReaction.listFrom(j['reactions']),
  );

  final String id;
  final int seq;
  final String kind;
  final String author;
  final String? authorName;

  /// The rep's photo, when they have one.
  final String? authorAvatarUrl;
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

  /// Null while the company has reactions off.
  final List<ChatReaction>? reactions;

  bool get mine => author == 'customer';
  bool get isSystem => kind == 'system' || kind == 'rating';

  String? get myReaction => reactions?.where((r) => r.mine).firstOrNull?.emoji;

  /// This message as it will be once the customer's reaction is `emoji`.
  ChatMessage reacted(String? emoji) => ChatMessage.fromJson({
    ...toJson().cast<String, dynamic>(),
    'reactions': [
      if (emoji != null) {'emoji': emoji, 'by': 'customer'},
      for (final r in reactions ?? const <ChatReaction>[])
        if (!r.mine) r.toJson(),
    ],
  });

  Map<String, Object?> toJson() => {
    'id': id,
    'seq': seq,
    'kind': kind,
    'author': author,
    'authorName': authorName,
    'authorAvatarUrl': authorAvatarUrl,
    'body': body,
    'replyTo': replyTo,
    'attachment': attachment?.toJson(),
    'masked': masked,
    'deleted': deleted,
    'meta': meta?.toJson(),
    'clientId': clientId,
    'at': at.toIso8601String(),
    if (reactions != null)
      'reactions': [for (final r in reactions!) r.toJson()],
  };
}

class ChatConversation {
  const ChatConversation({
    required this.id,
    required this.state,
    this.agentName,
    this.agentAvatarUrl,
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
      agentAvatarUrl: j['agentAvatarUrl'] as String?,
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

  /// The rep's photo, when they have one.
  final String? agentAvatarUrl;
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
    agentAvatarUrl: agentAvatarUrl,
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
    'agentAvatarUrl': agentAvatarUrl,
    'lastSeq': lastSeq,
    'customerReadSeq': customerReadSeq,
    'agentReadSeq': agentReadSeq,
    'customerDeliveredSeq': customerDeliveredSeq,
    'endedBy': endedBy,
    'rating': rating,
  };
}

/// Every colour a chat screen draws in one mode, from the server, already checked for readable contrast.
class ChatPalette {
  const ChatPalette({
    required this.background,
    required this.header,
    required this.onHeader,
    required this.accent,
    required this.onAccent,
    required this.mine,
    required this.onMine,
    required this.theirs,
    required this.onTheirs,
    required this.muted,
    required this.tick,
    required this.link,
  });

  static const keys = [
    'background',
    'header',
    'onHeader',
    'accent',
    'onAccent',
    'mine',
    'onMine',
    'theirs',
    'onTheirs',
    'muted',
    'tick',
    'link',
  ];

  /// Null unless every colour is present and well formed, so a screen falls back to its own palette.
  static ChatPalette? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final v = <String, String>{};
    for (final k in keys) {
      final c = raw[k];
      if (c is! String || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(c)) {
        return null;
      }
      v[k] = c;
    }
    return ChatPalette(
      background: v['background']!,
      header: v['header']!,
      onHeader: v['onHeader']!,
      accent: v['accent']!,
      onAccent: v['onAccent']!,
      mine: v['mine']!,
      onMine: v['onMine']!,
      theirs: v['theirs']!,
      onTheirs: v['onTheirs']!,
      muted: v['muted']!,
      tick: v['tick']!,
      link: v['link']!,
    );
  }

  final String background;
  final String header;
  final String onHeader;
  final String accent;
  final String onAccent;
  final String mine;
  final String onMine;
  final String theirs;
  final String onTheirs;
  final String muted;
  final String tick;
  final String link;

  Map<String, String> toJson() => {
    'background': background,
    'header': header,
    'onHeader': onHeader,
    'accent': accent,
    'onAccent': onAccent,
    'mine': mine,
    'onMine': onMine,
    'theirs': theirs,
    'onTheirs': onTheirs,
    'muted': muted,
    'tick': tick,
    'link': link,
  };
}

class ChatTheme {
  const ChatTheme({
    this.accent,
    this.teamName,
    this.avatarUrl,
    this.greeting = 'Hi! How can we help?',
    this.palette,
    this.light,
    this.dark,
  });

  factory ChatTheme.fromJson(Map<String, dynamic> j) {
    final colors = j['colors'] is Map ? j['colors'] as Map : const {};
    return ChatTheme(
      accent: j['accent'] as String?,
      teamName: j['teamName'] as String?,
      avatarUrl: j['avatarUrl'] as String?,
      greeting: j['greeting'] as String? ?? 'Hi! How can we help?',
      palette: j['palette'] as String?,
      light: ChatPalette.fromJson(colors['light']),
      dark: ChatPalette.fromJson(colors['dark']),
    );
  }

  final String? accent;
  final String? teamName;
  final String? avatarUrl;
  final String greeting;

  /// The preset palette chosen in the console, or null for one made from [accent].
  final String? palette;

  /// The server's colours for light and dark mode; null from older servers.
  final ChatPalette? light;
  final ChatPalette? dark;

  Map<String, Object?> toJson() => {
    'accent': accent,
    'teamName': teamName,
    'avatarUrl': avatarUrl,
    'greeting': greeting,
    'palette': palette,
    if (light != null && dark != null)
      'colors': {'light': light!.toJson(), 'dark': dark!.toJson()},
  };
}

/// Everything a chat screen draws. [status]: loading, ready, paused (trial over, unpaid), off, or offline (the cached
/// chat still shows and messages queue).
/// A notice about how the customer writes: a warning for foul language, or the strict warning once it keeps happening.
class ChatConduct {
  const ChatConduct({
    required this.level,
    required this.strikes,
    required this.text,
  });

  static ChatConduct? fromJson(Object? j) {
    if (j is! Map) return null;
    final level = j['level'];
    final text = j['text'];
    if (level is! String || text is! String) return null;
    return ChatConduct(
      level: level == 'strict' ? 'strict' : 'warning',
      strikes: _i(j['strikes']),
      text: text,
    );
  }

  /// `warning` or `strict`.
  final String level;
  final int strikes;
  final String text;

  bool get strict => level == 'strict';
}

/// How far the picture, voice note or file being sent has got.
typedef ChatUpload = ({String clientId, int percent});

class ChatSnapshot {
  const ChatSnapshot({
    this.upload,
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
    this.notify = true,
    this.conduct,
    this.highlight,
    this.agentFrame,
    this.agentSharing = false,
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
  final ChatUpload? upload;
  final String? error;

  /// Screen sharing: `asked` (the team asked to see this app's screen; show the consent sheet) or `on` (sharing).
  final String? screen;

  /// Who asked to see the screen.
  final String? screenAskedBy;

  /// Where the team last pointed on the shared screen, as fractions of its width and height, and when.
  final ({double x, double y, DateTime at})? point;

  /// The customer's chat notification switch: when off, replies do not push to this phone.
  final bool notify;

  /// Set when the last message used foul language; show it to the customer, then clear it with `dismissConduct`.
  final ChatConduct? conduct;

  /// The area the team marked on the shared screen, as fractions of its size.
  final ({double x, double y, double w, double h})? highlight;

  /// The latest picture of the team member's own screen, as a data URL.
  final String? agentFrame;
  final bool agentSharing;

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
    ChatUpload? Function()? upload,
    String? Function()? error,
    String? Function()? screen,
    String? Function()? screenAskedBy,
    ({double x, double y, DateTime at})? Function()? point,
    bool? notify,
    ChatConduct? Function()? conduct,
    ({double x, double y, double w, double h})? Function()? highlight,
    String? Function()? agentFrame,
    bool? agentSharing,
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
    upload: upload == null ? this.upload : upload(),
    error: error == null ? this.error : error(),
    screen: screen == null ? this.screen : screen(),
    screenAskedBy: screenAskedBy == null ? this.screenAskedBy : screenAskedBy(),
    point: point == null ? this.point : point(),
    notify: notify ?? this.notify,
    conduct: conduct == null ? this.conduct : conduct(),
    highlight: highlight == null ? this.highlight : highlight(),
    agentFrame: agentFrame == null ? this.agentFrame : agentFrame(),
    agentSharing: agentSharing ?? this.agentSharing,
  );
}

/// Merges by id, swapping a pending copy for the stored one with the same clientId; stored first, by seq.
List<ChatMessage> mergeChatMessages(List<ChatMessage> a, List<ChatMessage> b) {
  final stored = <String, ChatMessage>{};
  final pending = <String, ChatMessage>{};
  for (final m in [...a, ...b]) {
    if (m.pending || m.failed) {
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
