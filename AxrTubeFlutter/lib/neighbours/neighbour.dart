import '../downloads/silence.dart';
import 'beacon.dart';

/// Что телефон рассказывает о себе соседям.
class Greeting {
  const Greeting({
    required this.id,
    required this.system,
    required this.port,
    required this.silence,
    required this.sounds,
    required this.films,
    required this.wanted,
  });

  /// `null`, если это не приветствие.
  static Greeting? read(Object? json) {
    if (json case {'id': final String id, 'system': final String system, 'port': final int port}) {
      Set<String> ids(String key) => switch (json[key]) {
        final List<Object?> list => list.whereType<String>().toSet(),
        _ => const {},
      };
      final silence = switch (json['silence']) {
        final Map<String, Object?> map => Silence.read(map),
        _ => const Silence(),
      };
      return Greeting(
        id: id,
        system: system,
        port: port,
        silence: silence,
        sounds: ids('sounds'),
        films: ids('films'),
        wanted: ids('wanted'),
      );
    }
    return null;
  }

  /// Случайное имя на один запуск.
  final String id;

  /// «iPhone» или «Android».
  final String system;
  final int port;
  final Silence silence;

  /// Готовые ролики, из них с картинкой, и те, что ещё предстоит скачать.
  final Set<String> sounds, films, wanted;

  Map<String, Object?> toMap() => {
    'id': id,
    'system': system,
    'port': port,
    'silence': silence.toMap(),
    'sounds': sounds.toList(),
    'films': films.toList(),
    'wanted': wanted.toList(),
  };
}

/// Телефон, который отозвался.
class Neighbour {
  Neighbour(this.address, this.greeting, this.seenAt);

  final Address address;
  final Greeting greeting;
  final DateTime seenAt;
}
