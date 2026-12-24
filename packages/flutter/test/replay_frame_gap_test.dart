import 'package:flutter_test/flutter_test.dart';
import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:ft_engage_flutter/src/insights/replay_recorder.dart';

void main() {
  test(
    'a new screen inside the minimum gap is pictured late, not never',
    () async {
      final uploader = FrameUploader(
        store: MemoryStore(),
        clock: const SystemClock(),
        unmetered: () async => true,
        post: (_) async => 201,
      );
      final buffer = ReplayBuffer(
        config: const ReplayConfig(
          frames: FrameConfig(minGap: Duration(milliseconds: 200)),
        ),
        send: (_) async => ReplayDelivery.sent,
        installId: () => 'inst_00000001',
        platform: 'android',
      );
      final recorder = ReplayRecorder(
        buffer: buffer,
        frames: uploader,
        capture: (_) => null,
        settle: const Duration(milliseconds: 10),
      );
      var taken = 0;
      recorder.takeFrame = () async {
        taken += 1;
        return CapturedFrame(
          bytes: const [1],
          mime: 'image/png',
          width: 1,
          height: 1,
          hash: taken == 1 ? '0000000000000000' : 'ffffffffffffffff',
        );
      };
      recorder.sessionStarted('s0a1b2c3d');
      recorder.screenChanged('/a');
      await Future<void>.delayed(const Duration(milliseconds: 40));
      recorder.screenChanged('/b');
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(taken, 2);
      recorder.dispose();
    },
  );
}
