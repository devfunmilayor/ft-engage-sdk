import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'sealed_channel.dart';
import 'seal_policy.dart';

/// One line in a support chat.
class SupportChatMessage {
  const SupportChatMessage({
    required this.id,
    required this.author,
    required this.body,
    required this.at,
  });

  final String id;

  /// `customer`, `bot` (the AI agent), `agent` (a person from the team) or `system`.
  final String author;
  final String body;
  final DateTime at;

  bool get mine => author == 'customer';
}

/// The customer's chat with the app's team.
class SupportChat {
  const SupportChat({
    required this.id,
    required this.status,
    this.messages = const [],
    this.call,
  });

  /// A ringing or active call: (id, status, startedBy).
  final ({String id, String status, String startedBy})? call;

  final String? id;

  /// `bot`, `queued`, `assigned` or `resolved`; `none` before the first message.
  final String status;
  final List<SupportChatMessage> messages;

  bool get withPerson => status == 'assigned';
  bool get waitingForPerson => status == 'queued';

  static SupportChatMessage? _message(Object? m) {
    if (m is! Map) return null;
    final id = m['id'], author = m['author'], body = m['body'];
    final at = DateTime.tryParse('${m['at']}');
    if (id is! String || author is! String || body is! String || at == null) {
      return null;
    }
    return SupportChatMessage(id: id, author: author, body: body, at: at);
  }

  static List<SupportChatMessage> _messages(Object? raw) => [
    for (final m in raw is List ? raw : const []) ?_message(m),
  ];

  /// Reads `GET /v1/support/chat` or `POST /v1/support/chat`.
  static SupportChat fromJson(
    Object? json, {
    List<SupportChatMessage> before = const [],
  }) {
    final map = json is Map ? json : const {};
    final c = map['conversation'];
    final status = c is Map && c['status'] is String
        ? c['status'] as String
        : 'none';
    final id = c is Map && c['id'] is String ? c['id'] as String : null;
    final fresh = _messages(map['messages']);
    final seen = {for (final m in before) m.id};
    return SupportChat(
      id: id,
      status: status,
      messages: [...before, ...fresh.where((m) => !seen.contains(m.id))],
    );
  }

  /// Reads a `myChat` push from the live socket.
  static SupportChat? fromLive(Object? json) {
    if (json is! Map) return null;
    final status = json['status'];
    final c = json['call'];
    return SupportChat(
      id: json['id'] is String ? json['id'] as String : null,
      status: status is String ? status : 'none',
      messages: _messages(json['messages']),
      call: c is Map && c['id'] is String
          ? (
              id: c['id'] as String,
              status: '${c['status']}',
              startedBy: '${c['startedBy']}',
            )
          : null,
    );
  }
}

/// What happened when the customer asked for a person.
enum Handoff { connecting, teamUnavailable, failed }

/// Why a call to the team did not start.
enum CallRefusal {
  /// Nobody from the team is on the chat yet. Ask for a person first.
  needsAgent,

  /// The company has used this month's call minutes.
  minutesUsedUp,

  /// Every call is recorded, and the team's side cannot record right now.
  notRecordable,

  /// There is no chat yet. Send a message first.
  noChat,

  /// The team and the customer are already on a call in this chat.
  busy,

  /// The network or the server did not answer.
  unavailable,
}

/// The result of asking to call the team: a call to connect, or the reason there is none.
class SupportCallAttempt {
  const SupportCallAttempt.started(
    String this.callId,
    this.iceServers, {
    this.merged = false,
  }) : refusal = null;

  const SupportCallAttempt.refused(CallRefusal this.refusal)
    : callId = null,
      iceServers = const [],
      merged = false;

  /// True when the team was already ringing this chat: pressing call picked their call up, so answer it.
  final bool merged;
  final String? callId;
  final List<Map<String, dynamic>> iceServers;
  final CallRefusal? refusal;

  bool get ok => callId != null;
}

const _myChat =
    'subscription { myChat { id status messages { id author body at } call { id status startedBy } } }';

/// Opens the live socket for this device's chat only while someone listens, and closes it when they stop.
/// The server pushes each change; nothing polls. If the socket drops, it is opened again, a little later each time,
/// so a call from the team still reaches the device after a network change or an idle timeout.
Stream<SupportChat?> liveSupportChat({
  required Uri url,
  required String publicKey,
  required String installId,
  String? deviceSecret,
  WebSocketChannel Function(Uri url)? connect,
  Duration retryBase = const Duration(seconds: 1),
  SealPolicy seal = const SealPolicy(),
}) {
  WebSocketChannel? channel;
  Timer? retry;
  var listening = false;
  var failures = 0;
  late final StreamController<SupportChat?> out;
  late final Future<void> Function() reopen;

  void lost(WebSocketChannel ch) {
    if (!identical(channel, ch) || !listening || out.isClosed) return;
    channel = null;
    failures += 1;
    final steps = failures > 5 ? 5 : failures - 1;
    retry = Timer(retryBase * (1 << steps), () => reopen());
  }

  Future<void> open() async {
    if (!listening) return;
    final ch =
        (connect ??
        (u) => SealedChannel(
          WebSocketChannel.connect(u, protocols: ['graphql-transport-ws']),
          () => liveKey(u, policy: seal),
          required: seal.required,
        ))(url);
    channel = ch;
    try {
      await ch.ready;
      ch.stream.listen(
        (raw) {
          final m = jsonDecode(raw as String) as Map<String, dynamic>;
          switch (m['type']) {
            case 'connection_ack':
              ch.sink.add(
                jsonEncode({
                  'id': '1',
                  'type': 'subscribe',
                  'payload': {'query': _myChat},
                }),
              );
            case 'ping':
              ch.sink.add(jsonEncode({'type': 'pong'}));
            case 'next':
              failures = 0;
              final data = (m['payload'] as Map)['data'];
              if (data is Map && !out.isClosed) {
                out.add(SupportChat.fromLive(data['myChat']));
              }
          }
        },
        onDone: () => lost(ch),
        onError: (Object _) => lost(ch),
      );
      ch.sink.add(
        jsonEncode({
          'type': 'connection_init',
          'payload': {
            'authorization': 'Bearer $publicKey',
            'installId': installId,
            'deviceSecret': ?deviceSecret,
          },
        }),
      );
    } catch (_) {
      lost(ch);
    }
  }

  reopen = open;
  out = StreamController<SupportChat?>(
    onListen: () {
      listening = true;
      unawaited(open());
    },
    onCancel: () async {
      listening = false;
      retry?.cancel();
      final ch = channel;
      channel = null;
      await ch?.sink.close();
    },
  );
  return out.stream;
}
