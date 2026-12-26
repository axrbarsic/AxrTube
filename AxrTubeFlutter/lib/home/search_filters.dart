import 'dart:async';

import 'package:flutter/material.dart';

import '../feed/search_filter.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../look/touch.dart';
import '../settings/rows.dart';
import 'search_model.dart';

Future<void> openSearchFilters(BuildContext context, SearchModel model) async {
  final chosen = await showModalBottomSheet<SearchFilter>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (_) => _Sheet(model.filter),
  );
  if (chosen != null) await model.apply(chosen);
}

/// Метки выбранных условий: касание снимает условие.
class ChosenFilters extends StatelessWidget {
  const ChosenFilters({required this.model, super.key});

  final SearchModel model;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        children: [
          for (final option in model.filter.chosen)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Press(
                label: 'Снять фильтр: ${option.title}',
                squeezes: false,
                touch: Touch.choice,
                onTap: () => unawaited(model.apply(model.filter.without(option))),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(8)),
                  child: Row(
                    spacing: 6,
                    children: [
                      Text(
                        option.title,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: look.primary),
                      ),
                      Icon(Icons.close, size: 13, color: look.primary),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Sheet extends StatefulWidget {
  const _Sheet(this.filter);

  final SearchFilter filter;

  @override
  State<_Sheet> createState() => _SheetState();
}

class _SheetState extends State<_Sheet> {
  late SearchFilter _filter = widget.filter;

  Widget _choice<T extends SearchOption>(String title, List<T> options, T value) => ChoiceRow<T>(
    title: title,
    value: value,
    options: {for (final option in options) option: option.title},
    onChanged: (option) => setState(() => _filter = _filter.change(option)),
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Отмена')),
            const Expanded(
              child: Text(
                'Фильтры поиска',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
            ),
            TextButton(
              onPressed: () {
                Touch.act();
                Navigator.of(context).pop(_filter);
              },
              child: const Text('Применить'),
            ),
          ],
        ),
        SettingsSection(
          children: [
            _choice('Сортировка', SearchOrder.values, _filter.order),
            _choice('Дата публикации', SearchDate.values, _filter.date),
            _choice('Тип', SearchKind.values, _filter.kind),
            _choice('Длительность', SearchLength.values, _filter.length),
            ActionRow(
              title: 'Сбросить',
              onTap: _filter.isDefault ? null : () => setState(() => _filter = const SearchFilter()),
            ),
          ],
        ),
        const SizedBox(height: 16),
      ],
    ),
  );
}
