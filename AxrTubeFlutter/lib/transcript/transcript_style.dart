/// Вид бегущей стенограммы. Порядок и названия те же, что в версии для iPhone.
enum TranscriptStyle {
  sheet('Желе'),
  sea('Море слов'),
  wall('Монолит'),
  calm('Спокойный');

  const TranscriptStyle(this.title);
  final String title;

  /// Кнопка на стенограмме перебирает живые виды по кругу, спокойный выбирают в настройках.
  TranscriptStyle get next => switch (this) {
    sheet => sea,
    sea => wall,
    wall || calm => sheet,
  };
}
