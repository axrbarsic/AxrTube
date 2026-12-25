import 'dart:convert';

/// Одно из условий поиска; первый вариант ничего не ограничивает.
/// Порядок вариантов задан YouTube.
abstract interface class SearchOption implements Enum {
  String get title;
}

enum SearchOrder implements SearchOption {
  relevance('По актуальности'),
  rating('По рейтингу'),
  date('По дате'),
  views('По просмотрам');

  const SearchOrder(this.title);
  @override
  final String title;
}

enum SearchDate implements SearchOption {
  any('За всё время'),
  hour('За час'),
  today('Сегодня'),
  week('За неделю'),
  month('За месяц'),
  year('За год');

  const SearchDate(this.title);
  @override
  final String title;
}

enum SearchKind implements SearchOption {
  any('Любой'),
  video('Видео'),
  channel('Канал'),
  playlist('Плейлист'),
  movie('Фильм');

  const SearchKind(this.title);
  @override
  final String title;
}

enum SearchLength implements SearchOption {
  any('Любая'),
  short('До 4 минут'),
  medium('От 4 до 20 минут'),
  long('Больше 20 минут');

  const SearchLength(this.title);
  @override
  final String title;
}

/// Условия поиска. YouTube принимает их одной строкой: это сообщение protobuf в base64.
class SearchFilter {
  const SearchFilter({
    this.order = SearchOrder.relevance,
    this.date = SearchDate.any,
    this.kind = SearchKind.any,
    this.length = SearchLength.any,
  });

  final SearchOrder order;
  final SearchDate date;
  final SearchKind kind;
  final SearchLength length;

  List<SearchOption> get _options => [order, date, kind, length];

  /// Выбранное человеком.
  List<SearchOption> get chosen => [..._options.where((option) => option.index > 0)];
  bool get isDefault => chosen.isEmpty;

  SearchFilter change(SearchOption option) => SearchFilter(
    order: option is SearchOrder ? option : order,
    date: option is SearchDate ? option : date,
    kind: option is SearchKind ? option : kind,
    length: option is SearchLength ? option : length,
  );

  SearchFilter without(SearchOption option) => change(switch (option) {
    SearchOrder() => SearchOrder.relevance,
    SearchDate() => SearchDate.any,
    SearchKind() => SearchKind.any,
    _ => SearchLength.any,
  });

  /// `null`, когда условий нет.
  String? get code {
    final limits = _numbers([date.index, kind.index, length.index]);
    final message = [
      ..._numbers([order.index]),
      if (limits.isNotEmpty) ...[2 << 3 | 2, limits.length, ...limits],
    ];
    return message.isEmpty ? null : base64Encode(message);
  }

  /// Поля 1, 2, 3… с числами. Все они меньше 128 и занимают один байт.
  static List<int> _numbers(List<int> values) => [
    for (final (index, value) in values.indexed)
      if (value > 0) ...[(index + 1) << 3, value],
  ];
}
