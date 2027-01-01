import '../chat/chat_api.dart';
import 'items.dart';
import 'json.dart';

class MessengerApi {
  const MessengerApi(this._api);

  final ChatApi _api;

  Future<String> token() async => (await _api.open()).token;

  String _query(String path, Map<String, String?> q) {
    final set = {
      for (final e in q.entries)
        if (e.value != null && e.value!.isNotEmpty) e.key: e.value!,
    };
    return set.isEmpty ? path : '$path?${Uri(queryParameters: set).query}';
  }

  Future<Map<String, dynamic>> state() => _api.call('GET', '/v1/chat/state');

  Future<Map<String, dynamic>> history({String? cursor, String? query}) => _api
      .call('GET', _query('/v1/chat/history', {'cursor': cursor, 'q': query}));

  Future<Map<String, dynamic>> calls(CallFilter filter, {String? cursor}) =>
      _api.call(
        'GET',
        _query('/v1/chat/calls', {'filter': filter.name, 'cursor': cursor}),
      );

  Future<void> callsSeen() => _api.call('POST', '/v1/chat/calls/seen', {});

  Future<Map<String, dynamic>> startCall(String conversationId) =>
      _api.call('POST', '/v1/chat/calls', {'conversationId': conversationId});

  Future<Map<String, dynamic>> callAction(String callId, String action) =>
      _api.call(
        'POST',
        '/v1/chat/calls/${Uri.encodeComponent(callId)}/$action',
        {},
      );

  Future<void> removeCall(String? callId) => _api.call(
    'DELETE',
    callId == null
        ? '/v1/chat/calls'
        : '/v1/chat/calls/${Uri.encodeComponent(callId)}',
  );

  Future<Map<String, dynamic>> tickets({String? cursor}) =>
      _api.call('GET', _query('/v1/chat/tickets', {'cursor': cursor}));

  Future<Map<String, dynamic>> ticket(String id) =>
      _api.call('GET', '/v1/chat/tickets/${Uri.encodeComponent(id)}');

  Future<void> muteChat(String conversationId, bool muted) => _api.call(
    'PUT',
    '/v1/chat/conversations/${Uri.encodeComponent(conversationId)}/mute',
    {'muted': muted},
  );

  Future<void> emailChat(String conversationId) => _api.call(
    'POST',
    '/v1/chat/conversations/${Uri.encodeComponent(conversationId)}/email',
    {},
  );

  Future<Map<String, dynamic>> help({String? query, String? topic}) =>
      _api.call('GET', _query('/v1/chat/help', {'q': query, 'topic': topic}));

  Future<Map<String, dynamic>> helpArticle(String id) =>
      _api.call('GET', '/v1/chat/help/${Uri.encodeComponent(id)}');

  Future<void> helpFeedback(String id, bool helpful) => _api.call(
    'POST',
    '/v1/chat/help/${Uri.encodeComponent(id)}/feedback',
    {'helpful': helpful},
  );

  Future<Map<String, dynamic>> inbox() => _api.call('GET', '/v1/chat/inbox');

  Future<void> inboxAction(String action, List<String> ids) =>
      _api.call('POST', '/v1/chat/inbox/$action', {'ids': ids});

  Future<void> tour(int version, String status, int step) => _api.call(
    'PUT',
    '/v1/chat/tour',
    {'version': version, 'status': status, 'step': step},
  );

  static List<TicketItem> ticketItems(Map<String, dynamic> j) => [
    for (final t in asMaps(j['tickets'])) ?TicketItem.fromJson(t),
  ];

  static List<CallItem> callItems(Map<String, dynamic> j) => [
    for (final c in asMaps(j['calls'])) CallItem.fromJson(c),
  ];

  static List<HistoryItem> historyItems(Map<String, dynamic> j) => [
    for (final c in asMaps(j['chats'])) HistoryItem.fromJson(c),
  ];
}
