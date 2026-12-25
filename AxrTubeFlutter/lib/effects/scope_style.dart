/// Вид осциллографа боевого режима. Порядок и названия те же, что в версии для iPhone.
enum ScopeStyle {
  fog('Туман'),
  ridges('Волны 3D'),
  swarm('Рой'),
  pulse('Импульс'),
  beam('Луч');

  const ScopeStyle(this.title);
  final String title;

  ScopeStyle get next => values[(index + 1) % values.length];
}
