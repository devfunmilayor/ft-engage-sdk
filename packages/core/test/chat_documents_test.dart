import 'package:ft_engage_core/ft_engage_core.dart';
import 'package:test/test.dart';

void main() {
  test(
    'documents the chat accepts are recognised by type or by name, and nothing else is',
    () {
      const docx =
          'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      expect(chatDocumentMime('contract.docx'), docx);
      expect(
        chatDocumentMime('CONTRACT.DOCX', 'application/octet-stream'),
        docx,
      );
      expect(chatDocumentMime('x', docx), docx);
      expect(
        chatDocumentMime('data.csv', 'application/vnd.ms-excel'),
        'text/csv',
      );
      for (final bad in [
        'setup.exe',
        'archive.zip',
        'page.html',
        'logo.svg',
        'noextension',
      ]) {
        expect(chatDocumentMime(bad), isNull, reason: bad);
      }
      expect(chatDocumentExtensions, containsAll(['pdf', 'docx', 'xlsx']));
      expect(chatDocumentMaxBytes, 10 * 1024 * 1024);
    },
  );

  test('a document is told apart for its icon', () {
    expect(chatDocumentKind('a.pdf'), ChatDocumentKind.pdf);
    expect(chatDocumentKind('a.docx'), ChatDocumentKind.word);
    expect(chatDocumentKind('a.xlsx'), ChatDocumentKind.sheet);
    expect(chatDocumentKind('a.csv'), ChatDocumentKind.sheet);
    expect(chatDocumentKind('a.pptx'), ChatDocumentKind.slides);
    expect(chatDocumentKind('a.txt'), ChatDocumentKind.text);
    expect(chatDocumentKind('noextension'), ChatDocumentKind.pdf);
  });
}
