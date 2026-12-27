import 'dart:convert';
import 'dart:io';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

void main() {
  test('conformance: masking is the same on every platform', () {
    final fixture =
        jsonDecode(
              File(
                '../contracts/fixtures/conformance/masking.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    for (final c in fixture['cases'] as List<dynamic>) {
      final m = c as Map<String, dynamic>;
      expect(
        redactText(m['in'] as String, max: m['max'] as int? ?? 120),
        m['out'],
        reason: m['in'] as String,
      );
    }
  });

  test('conformance: the covered parts are the same on every platform', () {
    final spans =
        jsonDecode(
              File(
                '../contracts/fixtures/conformance/sensitive_spans.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    for (final c in spans['cases'] as List) {
      final text = c['in'] as String;
      expect(
        [for (final (a, b) in sensitiveSpans(text)) text.substring(a, b)],
        c['covered'],
        reason: text,
      );
    }
  });
}
