import 'dart:convert';
import 'dart:io';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

void main() {
  final cases =
      jsonDecode(
            File(
              '../contracts/fixtures/conformance/in_app_element_size.json',
            ).readAsStringSync(),
          )
          as List;
  for (final c in cases.cast<Map<String, dynamic>>()) {
    test(c['name'] as String, () {
      final got = resolveElementSize(
        InAppBlockBox.tryParse(c['box']),
        type: c['type'] as String,
        windowWidth: (c['windowWidth'] as num).toDouble(),
        room: (c['room'] as num).toDouble(),
        textScale: (c['textScale'] as num).toDouble(),
      );
      expect(got?.toJson(), c['expected']);
    });
  }

  test('each block keeps its own box', () {
    final design = InAppDesign.tryParse({
      'layout': 'modal',
      'pages': [
        {
          'blocks': [
            {
              'type': 'heading',
              'text': 'Hi',
              'box': {
                'phone': {'width': 120},
              },
            },
            {'type': 'divider'},
          ],
        },
      ],
    })!;
    final blocks = design.pages.single.blocks;
    expect(blocks.first.box!.phone.width, 120);
    expect(blocks.last.box, isNull);
  });
}
