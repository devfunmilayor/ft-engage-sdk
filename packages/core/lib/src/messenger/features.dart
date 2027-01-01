import 'json.dart';

enum MessengerTab { chats, calls, updates, help }

class WalkthroughInfo {
  const WalkthroughInfo({
    this.on = false,
    this.version = 1,
    this.done = false,
    this.step = 0,
    this.text = const {},
  });

  factory WalkthroughInfo.fromJson(Map<String, dynamic> j) => WalkthroughInfo(
    on: j['on'] == true,
    version: asInt(j['version']) ?? 1,
    done: j['done'] == true,
    step: asInt(j['step']) ?? 0,
    text: {
      for (final e in (asMap(j['text']) ?? const {}).entries)
        if (e.value is String) e.key: e.value as String,
    },
  );

  final bool on;
  final int version;
  final bool done;
  final int step;
  final Map<String, String> text;
}

/// A topic the project offers before a new chat.
class ChatTopicChoice {
  const ChatTopicChoice({
    required this.id,
    required this.title,
    this.hint = '',
  });

  final String id;
  final String title;
  final String hint;
}

class MessengerFeatures {
  const MessengerFeatures({
    this.chats = true,
    this.calls = false,
    this.customerCalls = false,
    this.history = false,
    this.inbox = false,
    this.tickets = false,
    this.help = false,
    this.attachments = true,
    this.voiceNotes = true,
    this.screenShare = true,
    this.assistant = false,
    this.reactions = false,
    this.walkthrough = const WalkthroughInfo(),
    this.order = const [MessengerTab.chats],
    this.first,
    this.replyTime,
    this.topics = const [],
    this.mute = false,
    this.mutedChats = const {},
    this.emailCopy = false,
  });

  factory MessengerFeatures.fromJson(Map<String, dynamic> j) {
    final tabs = asMap(j['tabs']) ?? const {};
    MessengerTab? tab(Object? name) =>
        MessengerTab.values.where((t) => t.name == name).firstOrNull;
    return MessengerFeatures(
      chats: j['chats'] == true,
      calls: j['calls'] == true,
      customerCalls: j['customerCalls'] == true,
      history: j['history'] == true,
      inbox: j['inbox'] == true,
      tickets: j['tickets'] == true,
      help: j['help'] == true,
      attachments: j['attachments'] == true,
      voiceNotes: j['voiceNotes'] == true,
      screenShare: j['screenShare'] == true,
      assistant: j['assistant'] == true,
      reactions: j['reactions'] == true,
      walkthrough: WalkthroughInfo.fromJson(
        asMap(j['walkthrough']) ?? const {},
      ),
      order: [for (final n in tabs['order'] as List? ?? const []) ?tab(n)],
      first: tab(tabs['first']),
      replyTime: asText(j['replyTime']),
      topics: [
        for (final t in asMaps(j['topics']))
          if (asText(t['id']) != null && asText(t['title']) != null)
            ChatTopicChoice(
              id: asText(t['id'])!,
              title: asText(t['title'])!,
              hint: asText(t['hint']) ?? '',
            ),
      ],
      mute: j['mute'] == true,
      mutedChats: {
        ...(j['mutedChats'] as List? ?? const []).whereType<String>(),
      },
      emailCopy: j['emailCopy'] == true,
    );
  }

  final bool chats;
  final bool calls;
  final bool customerCalls;
  final bool history;
  final bool inbox;
  final bool tickets;
  final bool help;
  final bool attachments;
  final bool voiceNotes;
  final bool screenShare;
  final bool assistant;
  final bool reactions;
  final WalkthroughInfo walkthrough;
  final List<MessengerTab> order;
  final MessengerTab? first;
  final String? replyTime;
  final List<ChatTopicChoice> topics;

  /// One chat can be silenced on this phone.
  final bool mute;
  final Set<String> mutedChats;

  /// The signed in customer can have a chat emailed to them.
  final bool emailCopy;

  MessengerFeatures withMuted(Set<String> muted) => MessengerFeatures(
    chats: chats,
    calls: calls,
    customerCalls: customerCalls,
    history: history,
    inbox: inbox,
    tickets: tickets,
    help: help,
    attachments: attachments,
    voiceNotes: voiceNotes,
    screenShare: screenShare,
    assistant: assistant,
    reactions: reactions,
    walkthrough: walkthrough,
    order: order,
    first: first,
    replyTime: replyTime,
    topics: topics,
    mute: mute,
    mutedChats: muted,
    emailCopy: emailCopy,
  );
}

class MessengerBadges {
  const MessengerBadges({this.chats, this.missedCalls, this.inbox});

  factory MessengerBadges.fromJson(Map<String, dynamic> j) => MessengerBadges(
    chats: asInt(j['chats']),
    missedCalls: asInt(j['missedCalls']),
    inbox: asInt(j['inbox']),
  );

  final int? chats;
  final int? missedCalls;
  final int? inbox;

  int get total => (chats ?? 0) + (missedCalls ?? 0) + (inbox ?? 0);
}
