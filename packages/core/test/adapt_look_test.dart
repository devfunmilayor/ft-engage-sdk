import 'dart:convert';
import 'dart:io';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

void main() {
  final dir = Directory('../contracts/fixtures/adapt');
  final files = dir.listSync().whereType<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  test('there are shared fixtures to run', () {
    expect(files.length, greaterThan(30));
  });

  for (final file in files) {
    test('adapt fixture ${file.uri.pathSegments.last}', () {
      final fixture =
          jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final design = InAppDesign.tryParse(fixture['design']);
      final env = EngageLookEnv.fromJson(
        fixture['env'] as Map<String, dynamic>,
      );
      final look = resolveLook(design!, env);
      expect(
        look == null ? null : jsonDecode(jsonEncode(look.toJson())),
        fixture['look'],
      );
    });
  }

  test('a fully failing colour pair lands on black or white', () {
    expect(ensureContrast(0xFF777777, 0xFF777777, 7), 0xFF000000);
    expect(contrastRatio(0xFF000000, 0xFFFFFFFF), closeTo(21, 1e-9));
  });

  test('the new keys change nothing a released SDK draws', () {
    Map<String, dynamic> design({required bool extra}) => {
      'layout': 'modal',
      if (extra) 'adapt': 1,
      'pages': [
        {
          'blocks': [
            {'type': 'text', 'text': 'Hi', if (extra) 'align': 'justify'},
            {
              'type': 'button',
              'label': 'Go',
              'actions': [
                {'type': 'close'},
              ],
              if (extra) 'row': 1,
            },
          ],
        },
      ],
      'style': {
        'accent': '#0B7A5A',
        if (extra) 'dark': {'accent': '#7BD8C0', 'buttonText': '#0A0B0E'},
      },
    };
    final plain = InAppDesign.tryParse(design(extra: false))!;
    final rich = InAppDesign.tryParse(design(extra: true))!;
    expect(rich.layout, plain.layout);
    expect(
      rich.pages.single.blocks.map((b) => b.runtimeType),
      plain.pages.single.blocks.map((b) => b.runtimeType),
    );
    expect(rich.style.accent, plain.style.accent);
    expect(plain.adapt, isNull);
    expect(rich.adapt, 1);
    expect(rich.pages.single.blocks.first.align, InAppAlign.justify);
    expect(rich.pages.single.blocks.last.row, 1);
    expect(rich.style.dark!.accent, 0xFF7BD8C0);
  });
}
