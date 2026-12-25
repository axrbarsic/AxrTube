import 'dart:io';

/// Вид бегущей стенограммы. Порядок и названия те же, что в версии для iPhone.
enum TranscriptStyle {
  sheet('Желе'),

  /// То же полотно над хребтами из «Волн 3D». Пока только на Android, на iPhone такого вида нет.
  flight('Полёт'),
  sea('Море слов'),
  wall('Монолит'),
  code('Код'),
  calm('Спокойный');

  const TranscriptStyle(this.title);
  final String title;

  /// Есть ли в приложении его собственный код: без него вида «Код» нет.
  static bool hasCode = Platform.isIOS || Platform.isAndroid;

  static bool hasFlight = Platform.isAndroid;

  static List<TranscriptStyle> get offered => [...values.where((style) => style.isOffered)];

  bool get isOffered => this == code ? hasCode : this != flight || hasFlight;

  /// Кнопка на стенограмме перебирает живые виды по кругу, спокойный выбирают в настройках.
  TranscriptStyle get next => switch (this) {
    sheet when hasFlight => flight,
    sheet || flight => sea,
    sea => wall,
    wall when hasCode => code,
    wall || code || calm => sheet,
  };
}
