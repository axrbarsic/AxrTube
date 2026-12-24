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

  double? get number => switch (raw) {
    final num value => value.toDouble(),
    final String value => double.tryParse(value),
    _ => null,
  };

  bool get isTrue => raw == true;

  List<Json> get list {
    final value = raw;
    return value is List ? [for (final item in value) Json(item)] : const [];
  }

  /// Текст интерфейса: одной строкой или кусками.
  String? get text {
    final simple = string ?? this['simpleText'].string ?? this['content'].string;
    if (simple != null) return simple;
    final runs = this['runs'].list;
    return runs.isEmpty ? null : runs.map((run) => run['text'].string ?? '').join();
  }

  /// Самая крупная картинка набора: YouTube перечисляет их по возрастанию.
  Uri? get picture => (this['thumbnails'].list.lastOrNull ?? this['sources'].list.lastOrNull)?['url'].link;

  /// Обходит вложенные поля по порядку. Если `visit` вернул `true`, внутрь не заходим.
  void walk(bool Function(String name, Json value) visit, {int depth = 60}) {
    if (depth <= 0) return;
    switch (raw) {
      case final Map<Object?, Object?> fields:
        for (final MapEntry(:key, :value) in fields.entries) {
          if (!visit('$key', Json(value))) Json(value).walk(visit, depth: depth - 1);
        }
      case final List<Object?> items:
        for (final item in items) {
          Json(item).walk(visit, depth: depth - 1);
        }
    }
  }

  /// Все поля с этим именем, на любой глубине.
  List<Json> all(String name) {
    final found = <Json>[];
    walk((key, value) {
      if (key == name) found.add(value);
      return key == name;
    });
    return found;
  }

  Json first(String name) => all(name).firstOrNull ?? const Json(null);

  Uri? get link {
    final value = string;
    if (value == null) return null;
    final uri = Uri.tryParse(value.startsWith('//') ? 'https:$value' : value);
    return uri != null && uri.hasScheme ? uri : null;
  }
}
