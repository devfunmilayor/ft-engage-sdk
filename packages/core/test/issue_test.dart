import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test(
    'a failed sign in is reported at once, masked, with what the person typed',
    () async {
      final transport = ScriptedTransport();
      final client = await makeClient(transport: transport);
      final delivered = await client.reportIssue(
        IssueKind.signInFailed,
        code: 'wrong_credentials',
        message: 'No account matches ada@example.com',
        screen: '/sign-in',
        httpStatus: 401,
        requestId: 'req_7f3a91',
        attemptedEmail: ' Ada@Example.com ',
        attemptedPhone: '+234 801 234 5678',
        props: {'method': 'email'},
      );
      expect(delivered, isTrue);
      final body = transport.to('/v1/issues').single.json;
      expect(body, {
        'issueId': 'iss_00000001',
        'installId': client.installId,
        'kind': 'sign_in_failed',
        'code': 'wrong_credentials',
        'message': 'No account matches •••@•••',
        'screen': '/sign-in',
        'httpStatus': 401,
        'requestId': 'req_7f3a91',
        'attemptedEmail': 'ada@example.com',
        'attemptedPhone': '+2348012345678',
        'props': {'method': 'email'},
        'at': epoch.toIso8601String(),
      });
    },
  );

  test(
    'secrets cannot be attached and bad contact details are left out',
    () async {
      final transport = ScriptedTransport();
      final client = await makeClient(transport: transport);
      expect(
        () => client.reportIssue(
          IssueKind.signInFailed,
          props: {'password': 'x'},
        ),
        throwsA(isA<InvalidEventException>()),
      );
      expect(
        () => client.reportIssue(IssueKind.appError, code: 'Bad Code'),
        throwsA(isA<InvalidEventException>()),
      );
      await client.reportIssue(
        IssueKind.signInFailed,
        attemptedEmail: 'not an email',
        attemptedPhone: '0801',
      );
      final body = transport.to('/v1/issues').single.json;
      expect(body.containsKey('attemptedEmail'), isFalse);
      expect(body.containsKey('attemptedPhone'), isFalse);
    },
  );

  test(
    'an issue that could not be sent is kept across restarts and sent once',
    () async {
      final store = MemoryStore();
      final transport = ScriptedTransport();
      final client = await makeClient(transport: transport, store: store);
      transport.script.add(const TransportException('offline'));
      expect(
        await client.reportIssue(IssueKind.paymentFailed, code: 'network'),
        isFalse,
      );
      expect(await store.read('ft_engage.issues'), contains('payment_failed'));
      final restarted = await makeClient(transport: transport, store: store);
      await restarted.flush(force: true);
      expect(transport.to('/v1/issues'), hasLength(2));
      await restarted.flush(force: true);
      expect(transport.to('/v1/issues'), hasLength(2));
    },
  );

  test(
    'nothing is reported without consent, and denying clears what waits',
    () async {
      final transport = ScriptedTransport();
      final client = await makeClient(
        transport: transport,
        requireConsent: true,
      );
      expect(await client.reportIssue(IssueKind.appError), isFalse);
      expect(transport.to('/v1/issues'), isEmpty);
      await client.setConsent(ConsentState.granted);
      transport.fallbackStatus = 503;
      await client.reportIssue(IssueKind.appError);
      await client.setConsent(ConsentState.denied);
      transport.fallbackStatus = 200;
      await client.setConsent(ConsentState.granted);
      await client.flush(force: true);
      expect(transport.to('/v1/issues'), hasLength(1));
    },
  );
}
