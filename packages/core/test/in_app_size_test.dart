import 'dart:convert';
import 'dart:io';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

void main() {
  final cases =
      jsonDecode(
            File(
              '../contracts/fixtures/conformance/in_app_size.json',
            ).readAsStringSync(),
          )
          as List;
  for (final c in cases.cast<Map<String, dynamic>>()) {
    test(c['name'] as String, () {
      final w = c['window'] as Map<String, dynamic>;
      double v(String k, [double or = 0]) => (w[k] as num?)?.toDouble() ?? or;
      final got = resolveInAppSize(
        InAppSize.tryParse(c['size']),
        c['layout'] as String,
        InAppWindow(
          v('width'),
          v('height'),
          safeTop: v('safeTop'),
          safeBottom: v('safeBottom'),
          safeLeft: v('safeLeft'),
          safeRight: v('safeRight'),
          textScale: v('textScale', 1),
        ),
      );
      expect(got?.toJson(), c['expected']);
    });
  }
}
