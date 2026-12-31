Map<String, dynamic>? asMap(Object? v) =>
    v is Map ? v.cast<String, dynamic>() : null;

List<Map<String, dynamic>> asMaps(Object? v) => [
  if (v is List)
    for (final e in v)
      if (e is Map) e.cast<String, dynamic>(),
];

String? asText(Object? v) => v is String && v.isNotEmpty ? v : null;

int? asInt(Object? v) => v is num ? v.toInt() : null;

DateTime? asTime(Object? v) => v is String ? DateTime.tryParse(v) : null;
