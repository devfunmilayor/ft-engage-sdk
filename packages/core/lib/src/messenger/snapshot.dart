import '../chat/chat_models.dart';
import '../inbox.dart';
import 'features.dart';
import 'items.dart';

class MessengerSnapshot {
  const MessengerSnapshot({
    this.status = 'loading',
    this.theme = const ChatTheme(),
    this.features = const MessengerFeatures(),
    this.badges = const MessengerBadges(),
    this.teamOnline,
    this.call,
    this.history,
    this.historyCursor,
    this.query = '',
    this.calls,
    this.callsCursor,
    this.filter = CallFilter.all,
    this.inbox,
    this.agentShowing = false,
    this.inboxSignIn = false,
    this.pins = const {},
  });

  final String status;
  final ChatTheme theme;
  final MessengerFeatures features;
  final MessengerBadges badges;
  final bool? teamOnline;
  final ActiveCall? call;
  final List<HistoryItem>? history;
  final String? historyCursor;
  final String query;
  final List<CallItem>? calls;
  final String? callsCursor;
  final CallFilter filter;
  final List<InboxMessage>? inbox;
  final bool agentShowing;
  final bool inboxSignIn;
  final Set<String> pins;

  MessengerSnapshot copyWith({
    String? status,
    ChatTheme? theme,
    MessengerFeatures? features,
    MessengerBadges? badges,
    bool? Function()? teamOnline,
    ActiveCall? Function()? call,
    List<HistoryItem>? history,
    String? Function()? historyCursor,
    String? query,
    List<CallItem>? calls,
    String? Function()? callsCursor,
    CallFilter? filter,
    List<InboxMessage>? inbox,
    bool? agentShowing,
    bool? inboxSignIn,
    Set<String>? pins,
  }) => MessengerSnapshot(
    status: status ?? this.status,
    theme: theme ?? this.theme,
    features: features ?? this.features,
    badges: badges ?? this.badges,
    teamOnline: teamOnline == null ? this.teamOnline : teamOnline(),
    call: call == null ? this.call : call(),
    history: history ?? this.history,
    historyCursor: historyCursor == null ? this.historyCursor : historyCursor(),
    query: query ?? this.query,
    calls: calls ?? this.calls,
    callsCursor: callsCursor == null ? this.callsCursor : callsCursor(),
    filter: filter ?? this.filter,
    inbox: inbox ?? this.inbox,
    agentShowing: agentShowing ?? this.agentShowing,
    inboxSignIn: inboxSignIn ?? this.inboxSignIn,
    pins: pins ?? this.pins,
  );
}
