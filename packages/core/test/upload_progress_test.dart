import 'dart:typed_data';

import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  test('an upload says how many bytes have gone, ending at the size', () async {
    final sent = <int>[];
    final client = MockClient((r) async {
      expect(r.bodyBytes.length, 40000);
      expect(r.headers['content-type'], 'image/jpeg');
      return http.Response('', 200);
    });
    final status = await DefaultChatHttp(client).putReporting(
      Uri.parse('https://storage.test/put'),
      {'content-type': 'image/jpeg'},
      Uint8List(40000),
      sent.add,
    );
    expect(status, 200);
    expect(sent, [16384, 32768, 40000]);
  });
}
