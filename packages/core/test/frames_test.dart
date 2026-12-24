import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('the average hash is stable and near pictures are near', () {
    final dark = List.filled(32, 10) + List.filled(32, 200);
    expect(averageHash(dark), '00000000ffffffff');
    final nudged = [...dark]..[0] = 250;
    expect(hashDistance(averageHash(dark), averageHash(nudged)), 1);
    expect(newFrameId(), matches(RegExp(r'^f[0-9a-f]{16}$')));
  });

  group('uploads', () {
    late MemoryStore store;
    late FakeClock clock;
    late List<Map<String, Object?>> posted;
    late bool wifi;
    late int status;

    FrameUploader make({FrameConfig config = const FrameConfig()}) =>
        FrameUploader(
          store: store,
          clock: clock,
          config: config,
          unmetered: () async => wifi,
          post: (f) async {
            posted.add(f);
            return status;
          },
        );

    Map<String, Object?> frame(int bytes) => {
      'id': 'f${posted.length}',
      'data': 'A' * (bytes * 4 ~/ 3),
    };

    setUp(() {
      store = MemoryStore();
      clock = FakeClock(DateTime.utc(2026, 12, 1, 9));
      posted = [];
      wifi = false;
      status = 201;
    });

    test('error frames go on mobile data; the rest wait for Wi-Fi', () async {
      final up = make(config: const FrameConfig(everythingOnMobileData: false));
      await up.add(frame(1000), urgent: false);
      await up.add(frame(1000), urgent: true);
      expect(posted, hasLength(1));
      expect(up.waiting, 1);
      wifi = true;
      await up.pump();
      expect(posted, hasLength(2));
      expect(up.waiting, 0);
    });

    test('the daily budget holds, and a new day starts again', () async {
      final up = make(config: const FrameConfig(dailyBytes: 2500));
      await up.add(frame(1000), urgent: true);
      await up.add(frame(1000), urgent: true);
      await up.add(frame(1000), urgent: true);
      expect(posted, hasLength(2));
      clock.advance(const Duration(days: 1));
      await up.add(frame(1000), urgent: true);
      expect(posted, hasLength(3));
    });

    test('replay turned off stops all frames', () async {
      final up = make();
      status = 403;
      await up.add(frame(10), urgent: true);
      await up.add(frame(10), urgent: true);
      expect(posted, hasLength(1));
    });

    test('by default every frame goes on mobile data too', () async {
      final up = make();
      await up.add(frame(1000), urgent: false);
      expect(posted, hasLength(1));
      expect(up.waiting, 0);
    });

    test(
      'a frame over today budget waits for tomorrow instead of being lost',
      () async {
        final up = make(config: const FrameConfig(dailyBytes: 1500));
        await up.add(frame(1000), urgent: false);
        await up.add(frame(1000), urgent: false);
        expect(posted, hasLength(1));
        expect(up.waiting, 1);
        clock.advance(const Duration(days: 1));
        await up.pump();
        expect(posted, hasLength(2));
        expect(up.waiting, 0);
      },
    );

    test(
      'a device not yet known is tried again, then given up on after five tries',
      () async {
        final up = make();
        status = 404;
        await up.add(frame(10), urgent: false);
        expect(up.waiting, 1);
        for (var i = 0; i < 3; i++) {
          await up.pump();
          expect(up.waiting, 1, reason: 'try ${i + 2}');
        }
        await up.pump();
        expect(up.waiting, 0);
        expect(posted, hasLength(5));
        expect(posted.every((f) => !f.containsKey('tries')), isTrue);
      },
    );

    test('a picture the server refuses for good is not kept', () async {
      final up = make();
      status = 413;
      await up.add(frame(10), urgent: false);
      expect(up.waiting, 0);
      status = 400;
      await up.add(frame(10), urgent: false);
      expect(up.waiting, 0);
    });

    test('an error frame that fails to send is kept and sent later', () async {
      final up = make();
      status = 503;
      await up.add(frame(10), urgent: true);
      expect(up.waiting, 1);
      status = 201;
      await up.pump();
      expect(up.waiting, 0);
    });

    test('waiting frames are retried on their own', () async {
      final up = make(
        config: const FrameConfig(retryEvery: Duration(milliseconds: 20)),
      );
      status = 503;
      await up.add(frame(10), urgent: false);
      expect(up.waiting, 1);
      status = 201;
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(up.waiting, 0);
      up.clear();
    });

    test('frames that cannot be sent wait for the next pump', () async {
      final up = make(config: const FrameConfig(everythingOnMobileData: true));
      status = 503;
      await up.add(frame(10), urgent: false);
      expect(up.waiting, 1);
      status = 201;
      await up.pump();
      expect(up.waiting, 0);
    });
  });

  test('a frame is placed in the replay with why it was taken', () {
    final sent = <Map<String, Object?>>[];
    final buffer = ReplayBuffer(
      config: const ReplayConfig(),
      send: (c) async {
        sent.add(c);
        return ReplayDelivery.sent;
      },
      installId: () => 'inst_00000001',
      platform: 'android',
      clock: FakeClock(DateTime.utc(2026, 12, 1, 9)),
    );
    buffer.session('s0a1b2c3d');
    expect(
      buffer.frame(
        id: 'f0123456789abcdef',
        width: 360,
        height: 780,
        why: FrameReason.error,
        level: PrivacyLevel.inputs,
        hash: '00ff00ff00ff00ff',
      ),
      isTrue,
    );
  });
}
