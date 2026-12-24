import 'dart:convert';
import 'dart:typed_data';

import 'package:ft_engage_core/ft_engage_core.dart';

/// Answers like the server and prints what the chat engine sends.
class ChatCapture implements ChatHttp {
  int seq = 0;

  @override
  Future<(int, String)> send(
    String method,
    Uri url,
    Map<String, String> headers, [
    String? body,
  ]) async {
    final b = body == null ? null : jsonDecode(body);
    final conv = {
      'id': '5b1c2d3e-0000-4000-8000-000000000001',
      'state': 'agent',
      'agentName': 'Ada',
      'lastSeq': seq,
      'customerReadSeq': 0,
      'agentReadSeq': 0,
      'customerDeliveredSeq': seq,
      'endedBy': null,
      'endedAt': null,
      'rating': null,
      'createdAt': '2026-12-08T10:00:00.000Z',
      'call': null,
    };
    switch (url.path) {
      case '/v1/chat/session':
        print(jsonEncode({'kind': 'chatsession_request', 'payload': b}));
        return (
          200,
          jsonEncode({
            'token': 'cs1.p.s',
            'expiresAt': DateTime.now()
                .add(const Duration(hours: 1))
                .toUtc()
                .toIso8601String(),
            'state': 'trial',
            'trialEndsAt': null,
            'theme': {
              'accent': null,
              'teamName': null,
              'avatarUrl': null,
              'greeting': null,
            },
            'options': {'dataSaver': false, 'blockScreenshots': false},
            'conversations': [],
          }),
        );
      case '/v1/chat/uploads':
        return (
          201,
          jsonEncode({
            'conversationId': conv['id'],
            'key': 'chat/p1/${conv['id']}/a$seq.bin',
            'url': 'https://storage.example/put',
          }),
        );
      case '/v1/chat/messages' when method == 'POST':
        print(jsonEncode({'kind': 'chatsend', 'payload': b}));
        seq += 1;
        conv['lastSeq'] = seq;
        final m = b as Map;
        return (
          200,
          jsonEncode({
            'conversation': conv,
            'messages': [
              {
                'id': '6c2d3e4f-0000-4000-8000-00000000000$seq',
                'seq': seq,
                'kind': m['kind'],
                'author': 'customer',
                'authorName': null,
                'body': m['body'],
                'replyTo': m['replyTo'],
                'attachment': null,
                'masked': false,
                'deleted': false,
                'meta': null,
                'clientId': m['clientId'],
                'at': DateTime.now().toUtc().toIso8601String(),
              },
            ],
          }),
        );
    }
    return (200, jsonEncode({'conversation': conv, 'messages': []}));
  }

  @override
  Future<int> put(
    Uri url,
    Map<String, String> headers,
    Uint8List bytes,
  ) async => 200;
}

Future<void> emitChat() async {
  final chat = await FtEngageChat.start(
    chatKey: 'ck_test_abcdefghijklmnopqrstuvwxyz0123',
    endpoint: 'https://api.example.com',
    installId: 'inst_k3j4h5g6f7d8',
    userId: 'user_42',
    userHash: '0' * 64,
    userHashExpiresAt: 1893456000,
    http: ChatCapture(),
  );
  chat.send('My transfer failed');
  final pending = chat.snapshot.messages.first.id;
  chat.send('₦25,000', replyTo: pending);
  chat.sendMedia(
    'image',
    Uint8List(4),
    'image/jpeg',
    extra: const ChatAttachment(
      key: '',
      mime: 'image/jpeg',
      w: 1200,
      h: 1600,
      thumb: '/9j/4AAQSkZJRgABAQ==',
    ),
  );
  chat.sendMedia(
    'voice',
    Uint8List(4),
    'audio/mp4',
    extra: const ChatAttachment(
      key: '',
      mime: 'audio/mp4',
      durationMs: 14000,
      waveform: [4, 20, 60, 100],
    ),
  );
  for (var i = 0; i < 50; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    if (chat.snapshot.messages.every((m) => !m.pending)) break;
  }
  chat.dispose();
}

class Capture implements Transport, ReadTransport {
  final List<(String, String)> posts = [];

  @override
  Future<TransportResponse> get(Uri url, Map<String, String> headers) async =>
      url.path == '/v1/integrity/challenge'
      ? const TransportResponse(
          200,
          '{"nonce":"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"}',
        )
      : const TransportResponse(404, '{}');

  @override
  Future<TransportResponse> post(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    posts.add((url.path, body));
    return const TransportResponse(200, '{}');
  }
}

Future<void> main() async {
  await emitChat();
  final capture = Capture();
  final client = await EngageClient.create(
    config: EngageConfig(
      publicKey: 'pk_test_abcdefghijklmnopqrstuvwxyz012345',
      endpoint: Uri.parse('https://api.example.com'),
    ),
    transport: capture,
  );
  await client.identify('user_1');
  await client.track('app.opened');
  await client.track(
    'signup.completed',
    props: {'plan': 'free', 'step': 3, 'invited': true, 'ref': null},
    screen: 'Signup',
  );
  await client.register(
    const RegisterInfo(
      platform: 'android',
      appVersion: '1.0.0',
      timezone: 'WAT',
      locale: 'en-NG',
      pushStatus: 'granted',
      pushToken: 'fcm_token_0000000000000000',
    ),
  );
  await client.register(
    RegisterInfo(
      platform: 'android',
      appId: 'ng.example.wallet',
      deviceModel: 'Pixel 9',
      pushButtons: true,
      installedAt: DateTime.utc(2026, 12, 1, 9, 30),
      appUpdatedAt: DateTime.utc(2026, 12, 20, 18, 0, 0, 0, 5),
    ),
  );
  await client.handleLink(Uri.parse('https://acme.links.example/offer'));
  await client.markInboxRead(['5b1c2d3e-0000-4000-8000-000000000001']);
  await client.removeFromInbox(['5b1c2d3e-0000-4000-8000-000000000001']);
  await client.recordConsent({
    'analytics': true,
    'marketing_email': false,
  }, language: 'en');
  await client.checkIntegrity(
    platform: 'android',
    checks: () => ['root', 'debugger'],
    force: true,
  );
  await client.register(
    const RegisterInfo(platform: 'ios', pushStatus: 'denied'),
  );
  await client.identify(
    'user_2',
    userHash:
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
    userHashExpiresAt: DateTime.utc(2030),
    email: 'ada@example.com',
    phone: '+2348012345678',
    traits: {'plan': 'free', 'age': 31, 'verified': false, 'nickname': null},
    marketingConsent: {
      MarketingChannel.email: true,
      MarketingChannel.whatsapp: false,
    },
  );
  final insights = InsightsRecorder(
    config: const InsightsConfig(),
    track: client.track,
  );
  insights.screenViewed('/order/8841');
  insights.metrics(offset: 640, contentHeight: 3200);
  for (var i = 0; i < 3; i++) {
    insights.tap(
      const TapSample(
        x: 100,
        y: 200,
        viewportWidth: 400,
        viewportHeight: 800,
        dead: true,
        target: 'buy_button',
      ),
    );
  }
  insights.scroll(0.62, offset: 1200, contentHeight: 3200);
  insights.screenViewed('signup');
  insights.leaveScreen();
  await Future<void>.delayed(Duration.zero);
  await client.flush(force: true);
  await client.reportAttribution(
    referrer: 'ftclick=3f2b8c1e-1111-4222-8333-444455556666&utm_source=meta',
  );
  await client.reportIssue(
    IssueKind.signInFailed,
    code: 'wrong_credentials',
    message: 'Incorrect email or password for ada@example.com',
    screen: '/sign-in',
    httpStatus: 401,
    requestId: 'req_7f3a91',
    attemptedEmail: 'ada@example.com',
    props: {'method': 'email'},
  );
  await client.reportIssue(IssueKind.appError);
  await client.logout();
  final replay = ReplayBuffer(
    config: const ReplayConfig(),
    installId: () => client.installId,
    platform: 'android',
    send: (chunk) async {
      print(jsonEncode({'kind': 'replay', 'payload': chunk}));
      return ReplayDelivery.sent;
    },
  );
  replay.session('s0a1b2c3d');
  replay.screen('/home');
  replay.snapshot(
    width: 390,
    height: 844,
    scrollOffset: 0,
    nodes: [
      ['x', 0, 0, 390, 844, 4294967295],
      ['t', 20, 60, 200, 24],
      ['i', 20, 100, 350, 180],
      ['b', 20, 300, 350, 48, 4278190335],
      ['f', 20, 360, 350, 48],
      ['m', 20, 420, 350, 100],
    ],
  );
  replay.tap(195, 320);
  replay.tap(195, 320, dead: true, rage: true);
  replay.scroll(640, contentHeight: 3200);
  replay.swipe(100, 600, 100, 200, millis: 240);
  replay.mark('focus');
  replay.mark('bg');
  replay.mark('fg');
  replay.frame(
    id: 'f0123456789abcdef',
    width: 360,
    height: 780,
    why: FrameReason.error,
    level: PrivacyLevel.inputs,
    hash: '00ff00ff00ff00ff',
  );
  replay.frame(
    id: 'f0123456789abcde0',
    width: 480,
    height: 1040,
    why: FrameReason.change,
    level: const FrameConfig().level,
  );
  await replay.flush(end: true);
  // As large as a sharp picture gets, so the size limit is checked too.
  await client.postFrame(
    framePayload(
      installId: client.installId,
      sid: 's0a1b2c3d',
      id: 'f0123456789abcde0',
      frame: CapturedFrame(
        bytes: Uint8List(640 * 1024),
        mime: 'image/webp',
        width: 480,
        height: 1040,
        hash: '00ff00ff00ff00ff',
      ),
    ),
  );
  for (final (path, body) in capture.posts) {
    if (path == '/v1/graphql') {
      final input =
          ((jsonDecode(body) as Map)['variables'] as Map)['input'] as Map;
      void emit(String kind, Object? payload) {
        if (payload != null) {
          print(jsonEncode({'kind': kind, 'payload': payload}));
        }
      }

      emit('register', input['register']);
      emit('identify', input['identify']);
      if (input['logout'] == true) {
        emit('unlink', {'installId': input['installId']});
      }
      for (final issue in (input['issues'] as List?) ?? const []) {
        emit('issue', issue);
      }
      emit('batch', input['events']);
      continue;
    }
    final kind = switch (path) {
      '/v1/register' => 'register',
      '/v1/identify' => 'identify',
      '/v1/logout' => 'unlink',
      '/v1/attribution/install' => 'attribution',
      '/v1/issues' => 'issue',
      '/v1/replay/frames' => 'replayframe',
      '/v1/attribution/open' => 'attribution_open',
      '/v1/inbox/read' || '/v1/inbox/delete' => 'inboxaction',
      '/v1/consent' => 'consentrecord',
      '/v1/integrity' => 'integrity',
      _ => 'batch',
    };
    print(jsonEncode({'kind': kind, 'payload': jsonDecode(body)}));
  }
}
