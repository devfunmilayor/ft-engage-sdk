const _byExtension = {
  'pdf': 'application/pdf',
  'txt': 'text/plain',
  'csv': 'text/csv',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'pptx':
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
};

/// The file extensions the chat accepts as documents.
const chatDocumentExtensions = ['pdf', 'txt', 'csv', 'docx', 'xlsx', 'pptx'];

/// The largest document the chat accepts, in bytes.
const chatDocumentMaxBytes = 10 * 1024 * 1024;

/// The document type for a file the chat accepts, from its own type or its
/// name, or null when it is not one.
String? chatDocumentMime(String name, [String? type]) {
  if (type != null && _byExtension.containsValue(type)) return type;
  final dot = name.lastIndexOf('.');
  return dot < 0 ? null : _byExtension[name.substring(dot + 1).toLowerCase()];
}

enum ChatDocumentKind { pdf, word, sheet, slides, text }

ChatDocumentKind chatDocumentKind(String name) {
  final dot = name.lastIndexOf('.');
  return switch (dot < 0 ? '' : name.substring(dot + 1).toLowerCase()) {
    'docx' => ChatDocumentKind.word,
    'xlsx' || 'csv' => ChatDocumentKind.sheet,
    'pptx' => ChatDocumentKind.slides,
    'txt' => ChatDocumentKind.text,
    _ => ChatDocumentKind.pdf,
  };
}
