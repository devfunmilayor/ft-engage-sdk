import 'dart:convert';

/// A button on an FT.Engage notification: its id, the label shown, and where
/// it opens, if anywhere.
class PushButton {
  const PushButton({required this.id, required this.label, this.link});

  final String id;
  final String label;
  final String? link;

  static final _id = RegExp(r'^[a-z0-9_-]{1,16}$');
  static final _link = RegExp(r'^\S{1,500}$');

  /// The FT.Engage send a notification belongs to, or `null` when it is not
  /// one of ours or is a silent uninstall check.
  static String? sendOf(Map<String, Object?> data) {
    if (data.containsKey('probe')) return null;
    final id = data['stepId'];
    return id is String && id.isNotEmpty && id.length <= 64 ? id : null;
  }

  /// The buttons a notification of ours carries, up to 3. Entries that are
  /// not valid are left out.
  static List<PushButton> listOf(Map<String, Object?> data) {
    final raw = data['buttons'];
    if (sendOf(data) == null || raw is! String) return const [];
    Object? list;
    try {
      list = jsonDecode(raw);
    } on FormatException {
      return const [];
    }
    if (list is! List) return const [];
    final out = <PushButton>[];
    for (final entry in list) {
      if (out.length == 3) break;
      if (entry is! Map) continue;
      final id = entry['id'];
      final label = entry['label'];
      final link = entry['link'];
      if (id is! String || !_id.hasMatch(id)) continue;
      if (label is! String || label.trim().isEmpty || label.length > 40) {
        continue;
      }
      out.add(
        PushButton(
          id: id,
          label: label,
          link: link is String && _link.hasMatch(link) ? link : null,
        ),
      );
    }
    return out;
  }

  /// Where a tap opens: the tapped button's own link, or the notification's
  /// deep link. `null` when the notification is not ours.
  static String? targetOf(Map<String, Object?> data, [String? button]) {
    if (sendOf(data) == null) return null;
    for (final b in listOf(data)) {
      if (b.id == button && b.link != null) return b.link;
    }
    final link = data['deepLink'];
    return link is String && link.isNotEmpty && link.length <= 500
        ? link
        : null;
  }
}
