import 'dart:ui';

import 'package:flutter/material.dart';

import 'look.dart';
import 'touch.dart';

/// Матовое стекло верхней и нижней панелей: лента уходит под него и размыто просвечивает.
class Glass extends StatelessWidget {
  const Glass({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
      child: ColoredBox(color: Look.of(context).background.withValues(alpha: 0.72), child: child),
    ),
  );
}

/// Сколько места снизу занимают вкладки вместе со свёрнутым роликом.
class TabBarHeight extends InheritedWidget {
  const TabBarHeight({required this.height, required super.child, super.key});

  final double height;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TabBarHeight>()?.height ?? MediaQuery.paddingOf(context).bottom;

  @override
  bool updateShouldNotify(TabBarHeight old) => old.height != height;
}

/// Ряд кнопок-фильтров с одной выбранной.
class ChipRow<T> extends StatelessWidget {
  const ChipRow({required this.items, required this.selected, required this.title, required this.onSelect, super.key});

  final List<T> items;
  final T selected;
  final String Function(T) title;
  final ValueChanged<T> onSelect;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, index) {
          final item = items[index], isOn = item == selected;
          return Semantics(
            button: true,
            selected: isOn,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                Touch.choice();
                onSelect(item);
              },
              child: Container(
                height: 32,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: isOn ? look.chipSelected : look.chip,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  title(item),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: isOn ? look.chipSelectedText : look.primary,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
