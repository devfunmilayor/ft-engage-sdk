import 'dart:convert';
import 'dart:io';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

void main() {
  final fixture =
      jsonDecode(
            File(
              '../contracts/fixtures/conformance/push_buttons.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  for (final c in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
    test('push buttons: ${c['name']}', () {
      final data = (c['data'] as Map<String, dynamic>).cast<String, Object?>();
      expect([
        for (final b in PushButton.listOf(data))
          {'id': b.id, 'label': b.label, 'link': b.link},
      ], c['buttons']);
      for (final e in (c['tapped'] as Map<String, dynamic>).entries) {
        expect(PushButton.targetOf(data, e.key), e.value, reason: e.key);
      }
    });
  }
}
