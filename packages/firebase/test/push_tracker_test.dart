import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_firebase/ft_engage_firebase.dart';

const send = '6f1c2a4e-1b2c-4d3e-8f90-123456789abc';

class FakeMessages implements PushMessages {
  final StreamController<Map<String, Object?>> arrivals =
      StreamController.broadcast();
  final StreamController<Map<String, Object?>> taps =
      StreamController.broadcast();
  Map<String, Object?>? launch;
  Object? launchError;

  @override
  Stream<Map<String, Object?>> get received => arrivals.stream;

  @override
  Stream<Map<String, Object?>> get opened => taps.stream;

  @override
  Future<Map<String, Object?>?> launchedBy() async {
    if (launchError != null) throw launchError!;
    return launch;
  }
}

void main() {
  late FakeMessages messages;
  late List<(String, Map<String, Object?>)> sent;
  late PushTracker tracker;

  setUp(() {
    messages = FakeMessages();
    sent = [];
    tracker = PushTracker(
      messages: messages,
      track: (name, {props = const {}}) async => sent.add((name, props)),
    );
  });

  test(
    'arrivals and taps of FT.Engage pushes are reported with the send',
    () async {
      await tracker.start();
      messages.arrivals.add({'stepId': send});
      messages.taps.add({'stepId': send});
      await pumpEventQueue();
      expect(sent.map((e) => e.$1), ['push.received', 'push.opened']);
      expect(sent.map((e) => e.$2), [
        {'send': send},
        {'send': send},
      ]);
    },
  );

  test(
    'the notification that launched the app counts as opened once',
    () async {
      messages.launch = {'stepId': send};
      await tracker.start();
      messages.taps.add({'stepId': send});
      await pumpEventQueue();
      expect(sent.single.$1, 'push.opened');
      expect(sent.single.$2, {'send': send});
    },
  );

  test('a support chat push opens the chat instead of a link', () async {
    final chats = <String>[];
    final links = <String>[];
    final t = PushTracker(
      messages: messages,
      track: (name, {props = const {}}) async => sent.add((name, props)),
      onChat: chats.add,
      onLink: links.add,
    );
    await t.start();
    const chat = '0b5d2f6a-1c2d-4e3f-9a0b-1c2d3e4f5a6b';
    messages.taps.add({
      'stepId': 'chat:$send',
      'ftengage_type': 'chat',
      'conversationId': chat,
      'deepLink': 'myapp://x',
    });
    messages.taps.add({
      'stepId': send,
      'ftengage_type': 'chat',
      'conversationId': 'not-an-id',
    });
    await pumpEventQueue();
    expect(chats, [chat]);
    expect(links, isEmpty);
    expect(PushTracker.chatOf({'conversationId': chat}), isNull);
  });

  test('other senders and uninstall checks are ignored', () async {
    await tracker.start();
    messages.arrivals.add({'campaign': 'someone else'});
    messages.arrivals.add({'probe': 'probe_inst_00000001'});
    messages.taps.add({'stepId': ''});
    messages.taps.add({'stepId': 42});
    await pumpEventQueue();
    expect(sent, isEmpty);
  });

  test('a failing launch lookup or track call never breaks the app', () async {
    messages.launchError = StateError('no firebase');
    final failing = PushTracker(
      messages: messages,
      track: (name, {props = const {}}) async => throw StateError('full'),
    );
    await failing.start();
    messages.taps.add({'stepId': send});
    await pumpEventQueue();
    await failing.stop();
  });

  test('stop ends listening', () async {
    await tracker.start();
    await tracker.stop();
    messages.taps.add({'stepId': send});
    await pumpEventQueue();
    expect(sent, isEmpty);
  });

  test('a tapped push with a deep link hands it to the app, once', () async {
    final links = <String>[];
    final linked = PushTracker(
      messages: messages,
      track: (name, {props = const {}}) async {},
      onLink: links.add,
    );
    messages.launch = {'stepId': send, 'deepLink': 'kudi://cards'};
    await linked.start();
    messages.taps.add({'stepId': send, 'deepLink': 'kudi://cards'});
    messages.taps.add({
      'stepId': '${send.substring(0, 35)}d',
      'deepLink': 'kudi://transfers',
    });
    messages.arrivals.add({'stepId': 'other', 'deepLink': 'kudi://ignored'});
    await pumpEventQueue();
    expect(links, ['kudi://cards', 'kudi://transfers']);
    expect(PushTracker.linkOf({'deepLink': 'x' * 501}), isNull);
    await linked.stop();
  });

  test(
    'a tap on a button the app drew opens that button and is reported with it',
    () async {
      final links = <String>[];
      final tracked = <Map<String, Object?>>[];
      final drawn = PushTracker(
        messages: messages,
        track: (name, {props = const {}}) async => tracked.add(props),
        onLink: links.add,
      );
      final data = {
        'stepId': 's7',
        'deepLink': 'kudi://home',
        'buttons': '[{"id":"pay","label":"Pay now","link":"kudi://pay"}]',
      };
      expect(PushTracker.buttonsOf(data).single.label, 'Pay now');
      await drawn.opened(data, button: 'pay');
      await drawn.opened(data, button: 'pay');
      await drawn.opened({...data, 'stepId': 's8'}, button: 'nope');
      expect(links, ['kudi://pay', 'kudi://home']);
      expect(tracked, [
        {'send': 's7', 'button': 'pay'},
        {'send': 's8'},
      ]);
    },
  );
}
