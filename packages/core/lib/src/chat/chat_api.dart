import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../device_secret.dart';
import 'chat_models.dart';

/// The trial ended unpaid ([state] paused) or chat is not turned on ([state] off).
class ChatPaused implements Exception {
  const ChatPaused(this.state);
  final String state;
}

bool chatSessionRefused(String code) =>
    code == 'identity_required' || code == 'device_proof_required';

class ChatProblem implements Exception {
  const ChatProblem(this.status, this.code);
  final int status;
  final String code;

  @override
  String toString() => 'ChatProblem($status, $code)';
}

/// HTTP for chat; swap it in tests.
abstract interface class ChatHttp {
  Future<(int, String)> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    String? body,
  ]);
  Future<int> put(Uri url, Map<String, String> headers, Uint8List bytes);
}

/// A [ChatHttp] that can also say how much of an upload has gone.
abstract interface class ProgressChatHttp implements ChatHttp {
  Future<int> putReporting(
    Uri url,
    Map<String, String> headers,
    Uint8List bytes,
    void Function(int sent) onSent,
  );
}

class _CountedPut extends http.BaseRequest {
  _CountedPut(Uri url, this.bytes, this.onSent) : super('PUT', url) {
    contentLength = bytes.length;
  }
  final Uint8List bytes;
  final void Function(int sent) onSent;

  @override
  http.ByteStream finalize() {
    super.finalize();
    return http.ByteStream(_chunks());
  }

  Stream<List<int>> _chunks() async* {
    for (var at = 0; at < bytes.length; at += 16384) {
      final end = at + 16384 < bytes.length ? at + 16384 : bytes.length;
      yield Uint8List.sublistView(bytes, at, end);
      onSent(end);
    }
  }
}

class DefaultChatHttp implements ProgressChatHttp {
  DefaultChatHttp([http.Client? client]) : _c = client ?? http.Client();
  final http.Client _c;

  @override
  Future<(int, String)> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    String? body,
  ]) async {
    final r = http.Request(method, url)..headers.addAll(headers);
    if (body != null) r.body = body;
    final res = await http.Response.fromStream(
      await _c.send(r).timeout(const Duration(seconds: 20)),
    );
    return (res.statusCode, res.body);
  }

  @override
  Future<int> put(
    Uri url,
    Map<String, String> headers,
    Uint8List bytes,
  ) async =>
      (await _c
              .put(url, headers: headers, body: bytes)
              .timeout(const Duration(seconds: 120)))
          .statusCode;

  @override
  Future<int> putReporting(
    Uri url,
    Map<String, String> headers,
    Uint8List bytes,
    void Function(int sent) onSent,
  ) async {
    // A browser takes the whole body before sending, so a count there would be wrong.
    if (identical(0, 0.0)) return put(url, headers, bytes);
    final request = _CountedPut(url, bytes, onSent)..headers.addAll(headers);
    final res = await _c.send(request).timeout(const Duration(seconds: 120));
    await res.stream.drain<void>();
    return res.statusCode;
  }
}

class ChatSession {
  const ChatSession({
    required this.token,
    required this.expiresAt,
    required this.theme,
    required this.dataSaver,
    required this.blockScreenshots,
    required this.conversations,
    this.raw = const {},
  });
  final String token;
  final DateTime expiresAt;
  final ChatTheme theme;
  final bool dataSaver;
  final bool blockScreenshots;
  final List<ChatConversation> conversations;
  final Map<String, dynamic> raw;
}

/// /v1/chat with an hour-long session from the chat key, renewed before it runs out.
class ChatApi {
  ChatApi({
    required String endpoint,
    required this.chatKey,
    required this.installId,
    required this.http,
    this.deviceSecret,
    this.userId,
    this.userHash,
    this.userHashExpiresAt,
    this.name,
    this.email,
    DateTime Function()? now,
  }) : base = endpoint.replaceAll(RegExp(r'/+$'), ''),
       _now = now ?? DateTime.now;

  final String base;
  final String chatKey;
  final String installId;
  final String? deviceSecret;
  final ChatHttp http;
  final String? userId;
  final String? userHash;
  final int? userHashExpiresAt;

  /// How the customer is shown to the team in the inbox, when the app knows them.
  final String? name;
  final String? email;
  final DateTime Function() _now;
  ChatSession? _session;
  Future<ChatSession>? _opening;

  /// The customer's chat notification switch, sent with each session.
  bool notify = true;
  bool messenger = false;
  bool _askedAsMessenger = false;
  bool _askingAsMessenger = false;

  bool get paused => _session?.raw['state'] == 'paused';

  static bool _worksPaused(String path) => [
    '/v1/chat/state',
    '/v1/chat/inbox',
    '/v1/chat/tour',
    '/v1/chat/help',
  ].any(path.startsWith);

  String get token => _session?.token ?? '';

  Map<String, dynamic> _json(String body) {
    try {
      final v = jsonDecode(body);
      return v is Map<String, dynamic> ? v : <String, dynamic>{};
    } on FormatException {
      return <String, dynamic>{};
    }
  }

  Future<ChatSession> open({bool force = false}) {
    final s = _session;
    if (!force &&
        s != null &&
        _askedAsMessenger == messenger &&
        s.expiresAt.difference(_now()).inMinutes >= 5) {
      return Future.value(s);
    }
    final running = _opening;
    if (running != null && _askingAsMessenger != messenger) {
      return running.then(
        (_) => open(force: force),
        onError: (Object _) => open(force: force),
      );
    }
    if (running != null) return running;
    final asMessenger = _askingAsMessenger = messenger;
    return _opening = () async {
      try {
        final (status, body) = await http.send(
          'POST',
          Uri.parse('$base/v1/chat/session'),
          {
            'authorization': 'Bearer $chatKey',
            'content-type': 'application/json',
            deviceSecretHeader: ?deviceSecret,
          },
          jsonEncode({
            'installId': installId,
            'userId': ?userId,
            'userHash': ?userHash,
            'userHashExpiresAt': ?userHashExpiresAt,
            'notify': notify,
            if (asMessenger) 'client': {'messenger': 1},
          }),
        );
        final j = _json(body);
        if (status == 402) throw ChatPaused(j['state'] as String? ?? 'paused');
        if (status == 403 && j['error'] == 'chat_not_enabled') {
          throw const ChatPaused('off');
        }
        if (status != 200) {
          throw ChatProblem(status, j['error'] as String? ?? 'session_failed');
        }
        final o = (j['options'] as Map?)?.cast<String, dynamic>() ?? const {};
        _askedAsMessenger = asMessenger;
        return _session = ChatSession(
          raw: j,
          token: j['token'] as String,
          expiresAt: DateTime.parse(j['expiresAt'] as String),
          theme: ChatTheme.fromJson(
            (j['theme'] as Map).cast<String, dynamic>(),
          ),
          dataSaver: o['dataSaver'] == true,
          blockScreenshots: o['blockScreenshots'] == true,
          conversations: [
            for (final c in j['conversations'] as List? ?? const [])
              ChatConversation.fromJson((c as Map).cast<String, dynamic>()),
          ],
        );
      } finally {
        _opening = null;
      }
    }();
  }

  Future<Map<String, dynamic>> call(
    String method,
    String path, [
    Map<String, Object?>? body,
    bool retried = false,
  ]) async {
    final session = await open();
    if (session.raw['state'] == 'paused' && !_worksPaused(path)) {
      throw const ChatPaused('paused');
    }
    final (status, text) = await http.send(method, Uri.parse('$base$path'), {
      'authorization': 'Bearer $token',
      if (body != null) 'content-type': 'application/json',
    }, body == null ? null : jsonEncode(body));
    final j = _json(text);
    if (status == 401 && !retried) {
      await open(force: true);
      return call(method, path, body, true);
    }
    if (status == 402) throw const ChatPaused('paused');
    if (status >= 300) {
      throw ChatProblem(status, j['error'] as String? ?? 'failed');
    }
    return j;
  }

  Future<(ChatConversation?, List<ChatMessage>, bool)> messages(
    String? conversationId, {
    int? since,
    int? before,
  }) async {
    final q = {
      'conversationId': ?conversationId,
      if (since != null) 'since': '$since',
      if (before != null) 'before': '$before',
    };
    final j = await call(
      'GET',
      '/v1/chat/messages?${Uri(queryParameters: q).query}',
    );
    return (
      j['conversation'] is Map
          ? ChatConversation.fromJson(
              (j['conversation'] as Map).cast<String, dynamic>(),
            )
          : null,
      [
        for (final m in j['messages'] as List? ?? const [])
          ChatMessage.fromJson((m as Map).cast<String, dynamic>()),
      ],
      j['more'] == true,
    );
  }

  /// Uploads straight to storage through a short-lived link; our servers never see the bytes.
  Future<(String, String)> upload(
    String? conversationId,
    String kind,
    String type,
    Uint8List bytes, {
    void Function(int sent)? onSent,
  }) async {
    final link = await call('POST', '/v1/chat/uploads', {
      'conversationId': ?conversationId,
      'kind': kind,
      'type': type,
      'size': bytes.length,
    });
    final url = Uri.parse(link['url'] as String);
    final headers = {'content-type': type};
    final transport = http;
    final status = onSent != null && transport is ProgressChatHttp
        ? await transport.putReporting(url, headers, bytes, onSent)
        : await transport.put(url, headers, bytes);
    if (status >= 300) throw ChatProblem(status, 'upload_failed');
    return (link['conversationId'] as String, link['key'] as String);
  }

  Future<String> mediaUrl(String key) async =>
      (await call(
            'GET',
            '/v1/chat/media?key=${Uri.encodeQueryComponent(key)}',
          ))['url']
          as String;
}
