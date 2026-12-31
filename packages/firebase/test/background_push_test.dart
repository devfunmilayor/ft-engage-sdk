import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_firebase/ft_engage_firebase.dart';
import 'package:ft_engage_firebase/src/push_arrivals_io.dart';

const send = '6f1c2a4e-1b2c-4d3e-8f90-123456789abc';

class NoMessages implements PushMessages {
  @override
  Stream<Map<String, Object?>> get received => const Stream.empty();

  @override
  Stream<Map<String, Object?>> get opened => const Stream.empty();

  @override
  Future<Map<String, Object?>?> launchedBy() async => null;
}

void main() {
  late Directory root;
  late FilePushArrivals arrivals;
  late List<(String, Map<String, Object?>)> sent;

  PushTracker tracker() => PushTracker(
    messages: NoMessages(),
    arrivals: arrivals,
    track: (name, {props = const {}}) async => sent.add((name, props)),
  );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('arrivals');
    arrivals = FilePushArrivals(root: () async => root);
    sent = [];
  });

  tearDown(() => root.delete(recursive: true));

  test('a background arrival is reported once when the app starts', () async {
    await keepBackgroundPush({'stepId': send}, arrivals: arrivals);
    await keepBackgroundPush({'stepId': send}, arrivals: arrivals);
    await tracker().start();
    await tracker().start();
    expect(sent.map((e) => e.$1), ['push.received']);
    expect(sent.single.$2, {'send': send});
  });

  test('silent checks, chat replies and other senders are not kept', () async {
    for (final data in <Map<String, Object?>>[
      {'stepId': send, 'probe': '1'},
      {'stepId': send, 'ftengage_type': 'chat', 'conversationId': send},
      {'title': 'x'},
      {'stepId': '../../escape'},
    ]) {
      await keepBackgroundPush(data, arrivals: arrivals);
    }
    expect(await arrivals.take(), isEmpty);
  });

  test('arrivals kept while away are reported on resume', () async {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    final memory = MemoryArrivals();
    final watching = PushTracker(
      messages: NoMessages(),
      arrivals: memory,
      track: (name, {props = const {}}) async => sent.add((name, props)),
    );
    await watching.start();
    memory.kept.add(send);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
    }
    await pumpEventQueue();
    expect(sent.map((e) => e.$1), ['push.received']);
    await watching.stop();
  });
}

class MemoryArrivals implements PushArrivals {
  final kept = <String>[];

  @override
  Future<void> keep(String send) async => kept.add(send);

  @override
  Future<List<String>> take() async {
    final all = [...kept];
    kept.clear();
    return all;
  }
}
