import 'dart:io';

/// Вид бегущей стенограммы. Порядок и названия те же, что в версии для iPhone.
enum TranscriptStyle {
  sheet('Желе'),
  sea('Море слов'),
  wall('Монолит'),
  code('Код'),
  calm('Спокойный');

  const TranscriptStyle(this.title);
  final String title;

  /// Есть ли в приложении его собственный код: без него вида «Код» нет.
  static bool hasCode = Platform.isIOS || Platform.isAndroid;

  static List<TranscriptStyle> get offered => [...values.where((style) => style != code || hasCode)];

  /// Кнопка на стенограмме перебирает живые виды по кругу, спокойный выбирают в настройках.
  TranscriptStyle get next => switch (this) {
    sheet => sea,
    sea => wall,
    wall when hasCode => code,
    wall || code || calm => sheet,
  };
}
