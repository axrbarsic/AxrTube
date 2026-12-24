/// Чтение чужого JSON без исключений: чего нет, то `null` или пустой список.
extension type const Json(Object? raw) {
  Json operator [](String key) {
    final value = raw;
    return Json(value is Map ? value[key] : null);
  }

  Json at(List<String> path) => path.fold(this, (place, key) => place[key]);

  bool get exists => raw != null;

  String? get string {
    final value = raw;
    return value is String ? value : null;
  }

  /// YouTube присылает числа то числом, то строкой.
  int? get integer => switch (raw) {
    final num value => value.toInt(),
    final String value => int.tryParse(value),
    _ => null,
  };

  bool get isTrue => raw == true;

  List<Json> get list {
    final value = raw;
    return value is List ? [for (final item in value) Json(item)] : const [];
  }

  /// Текст интерфейса: одной строкой или кусками.
  String? get text {
    final simple = string ?? this['simpleText'].string;
    if (simple != null) return simple;
    final runs = this['runs'].list;
    return runs.isEmpty ? null : runs.map((run) => run['text'].string ?? '').join();
  }

  Uri? get link {
    final value = string;
    if (value == null) return null;
    final uri = Uri.tryParse(value.startsWith('//') ? 'https:$value' : value);
    return uri != null && uri.hasScheme ? uri : null;
  }
}
