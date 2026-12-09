import 'dart:convert';
import 'dart:io';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

import 'support.dart';

Map<String, dynamic> fixture(String name) =>
    jsonDecode(
          File('../contracts/fixtures/valid/$name.json').readAsStringSync(),
        )
        as Map<String, dynamic>;

void main() {
  group('EngageAction', () {
    test('parses every kind and rejects what is unsafe or unknown', () {
      EngageAction? parse(Map<String, Object?> j) => EngageAction.tryParse(j);
      expect(parse({'type': 'close'})?.type, EngageActionType.close);
      expect(parse({'type': 'teleport'}), isNull);
      expect(parse({'type': 'openUrl', 'url': 'javascript:alert(1)'}), isNull);
      expect(parse({'type': 'deepLink', 'url': 'data:text/html,x'}), isNull);
      expect(
        parse({'type': 'openUrl', 'url': 'https://a.example/x'}),
        isNotNull,
      );
      expect(parse({'type': 'deepLink', 'url': 'myapp://topup'}), isNotNull);
      expect(parse({'type': 'openScreen', 'route': 'cards'}), isNull);
      expect(parse({'type': 'page', 'page': 9}), isNull);
      expect(parse({'type': 'track', 'event': 'Bad Name'}), isNull);
      expect(parse({'type': 'copy', 'value': ''}), isNull);
    });

    test('fills route parameters', () {
      final a = EngageAction.tryParse({
        'type': 'openScreen',
        'route': '/transfer/:id/to/:who',
        'params': {'id': '42', 'who': 'ada lovelace'},
      })!;
      expect(a.resolvedRoute, '/transfer/42/to/ada%20lovelace');
      expect(a.forApp, isTrue);
    });

    test(
      'a plain message link becomes a screen, a web page or a deep link',
      () {
        expect(
          EngageAction.fromLink('/cards')!.type,
          EngageActionType.openScreen,
        );
        expect(
          EngageAction.fromLink('https://a.example')!.type,
          EngageActionType.openUrl,
        );
        expect(
          EngageAction.fromLink('myapp://shop')!.type,
          EngageActionType.deepLink,
        );
        expect(EngageAction.fromLink('javascript:x'), isNull);
        expect(EngageAction.fromLink(null), isNull);
      },
    );
  });

  group('InAppDesign', () {
    test('every valid fixture parses and keeps what it draws', () {
      final modal = InAppDesign.tryParse(fixture('inappdesign_modal'))!;
      expect(modal.layout, InAppDesignLayout.modal);
      expect(modal.pages.single.blocks.map((b) => b.runtimeType).toList(), [
        ImageBlock,
        HeadingBlock,
        TextBlock,
        ButtonBlock,
        ButtonBlock,
      ]);
      expect(modal.style.accent, 0xFF0E7C66);
      expect(modal.style.radius, 20);
      final go = modal.pages.single.blocks[3] as ButtonBlock;
      expect(go.actions.map((a) => a.type), [
        EngageActionType.track,
        EngageActionType.openScreen,
      ]);

      final carousel = InAppDesign.tryParse(fixture('inappdesign_carousel'))!;
      expect(carousel.pages.length, 3);
      final last = carousel.pages.last.blocks;
      expect(last.whereType<RatingBlock>().single.emoji, isTrue);
      expect(last.whereType<CountdownBlock>().single.until.year, 2026);
      expect(last.whereType<CodeBlock>().single.code, 'GOLD25');

      final image = InAppDesign.tryParse(
        fixture('inappdesign_image_hotspots'),
      )!;
      expect(
        (image.pages.single.blocks.single as ImageBlock).hotspots.length,
        2,
      );
      expect(InAppDesign.tryParse(fixture('inappdesign_custom'))!.custom, {
        'kind': 'survey',
        'questions': ['How are we doing?'],
      });
      expect(
        InAppDesign.tryParse(fixture('inappdesign_banner'))!.style.closeButton,
        isFalse,
      );
    });

    test(
      'unknown blocks and actions are skipped, and an empty design is dropped',
      () {
        final d = InAppDesign.tryParse({
          'layout': 'modal',
          'pages': [
            {
              'blocks': [
                {'type': 'video', 'url': 'https://x.example/a.mp4'},
                {'type': 'text', 'text': 'Kept'},
                {
                  'type': 'button',
                  'label': 'Go',
                  'actions': [
                    {'type': 'teleport'},
                  ],
                },
              ],
            },
          ],
        })!;
        expect(d.pages.single.blocks.length, 1);
        expect(InAppDesign.tryParse({'layout': 'modal', 'pages': []}), isNull);
        expect(
          InAppDesign.tryParse({'layout': 'hologram', 'pages': []}),
          isNull,
        );
        expect(
          InAppDesign.tryParse({
            'layout': 'modal',
            'pages': [
              {
                'blocks': [
                  {'type': 'image', 'url': 'http://x.example/a.png'},
                ],
              },
            ],
          }),
          isNull,
        );
      },
    );

    test('a message keeps its priority, holdout and design', () {
      final m = InAppMessage.tryParse({
        'id': 'm',
        'trigger': {'event': 'a.b'},
        'layout': 'modal',
        'title': 'T',
        'body': 'B',
        'priority': 400,
        'holdout': true,
        'design': fixture('inappdesign_modal'),
      })!;
      expect(m.priority, 100);
      expect(m.holdout, isTrue);
      expect(m.design, isNotNull);
      final plain = InAppMessage.tryParse({
        'id': 'p',
        'trigger': {'event': 'a.b'},
        'layout': 'banner',
        'title': 'T',
        'body': 'B',
        'design': {'layout': 'nope'},
      })!;
      expect(plain.design, isNull);
      expect(plain.priority, 50);
    });
  });

  group('held messages', () {
    test('are reported once and stay held after a restart', () async {
      final store = MemoryStore();
      final tracked = <String>[];
      InAppEngine make() => InAppEngine(
        store: store,
        clock: FakeClock(DateTime.utc(2026, 12, 1)),
        track: (name, {props = const {}}) async => tracked.add(name),
        fetch: () async => jsonEncode({
          'messages': [
            {
              'id': 'h',
              'trigger': {'event': 'a.b'},
              'layout': 'modal',
              'title': 'T',
              'body': 'B',
              'holdout': true,
              'maxShows': 1,
              'minHoursBetween': 0,
            },
          ],
        }),
      );
      var engine = make();
      await engine.load();
      await engine.refresh(force: true);
      engine.onEvent('a.b', null);
      await Future<void>.delayed(Duration.zero);
      expect(tracked, ['inapp.held']);
      engine = make();
      await engine.load();
      await engine.refresh(force: true);
      engine.onEvent('a.b', null);
      await Future<void>.delayed(Duration.zero);
      expect(tracked, ['inapp.held'], reason: 'once per install and message');
    });
  });

  group('registerScreens', () {
    test(
      'sends valid screens, skips an unchanged list, and keeps them when offline',
      () async {
        final transport = ScriptedTransport();
        final clock = FakeClock(epoch);
        final client = await makeClient(transport: transport, clock: clock);
        final screens = [
          const EngageScreen(route: '/cards', name: 'Cards'),
          const EngageScreen(route: '/transfer/:id', name: 'Transfer'),
          const EngageScreen(route: 'bad', name: 'Nope'),
        ];
        expect(await client.registerScreens(screens), isTrue);
        final sent = transport.to('/v1/app/routes');
        expect(sent.length, 1);
        expect((sent.single.json['routes'] as List).length, 2);
        expect(sent.single.headers['authorization'], 'Bearer $testKey');
        expect(await client.registerScreens(screens), isTrue);
        expect(transport.to('/v1/app/routes').length, 1, reason: 'unchanged');
        clock.advance(const Duration(days: 8));
        expect(await client.registerScreens(screens), isTrue);
        expect(
          transport.to('/v1/app/routes').length,
          2,
          reason: 'a week later it is sent again',
        );

        transport.script.add(const TransportException('offline'));
        expect(
          await client.registerScreens([
            const EngageScreen(route: '/new', name: 'New'),
          ]),
          isFalse,
        );
        expect(
          await client.retryScreens(),
          isTrue,
          reason: 'the kept list goes out next time',
        );
        expect(transport.to('/v1/app/routes').length, 4);
        expect(await client.registerScreens(const []), isFalse);
      },
    );
  });
}
