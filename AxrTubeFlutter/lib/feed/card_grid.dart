import 'package:flutter/material.dart';

/// Сколько карточек встанет в ряд. На телефоне всегда одна.
int columnsFor(double width) => width < 700 ? 1 : (width / 320).floor().clamp(2, 6);

/// Карточки рядами. Высота ряда — по самой высокой, поэтому длинные названия не обрезаются.
class CardGrid extends StatelessWidget {
  const CardGrid({required this.count, required this.columns, required this.card, super.key});

  final int count, columns;
  final Widget Function(BuildContext context, int index) card;

  @override
  Widget build(BuildContext context) => columns == 1
      ? SliverList.builder(itemCount: count, itemBuilder: card)
      : SliverPadding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          sliver: SliverList.builder(
            itemCount: (count + columns - 1) ~/ columns,
            itemBuilder: (context, row) => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var place = row * columns; place < (row + 1) * columns; place++)
                  Expanded(
                    child: place < count
                        ? Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: ClipRRect(borderRadius: BorderRadius.circular(12), child: card(context, place)),
                          )
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
        );
}
