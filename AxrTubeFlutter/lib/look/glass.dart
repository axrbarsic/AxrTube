import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../app/services.dart';
import 'look.dart';
import 'touch.dart';

/// Матовое стекло верхней и нижней панелей: лента уходит под него и размыто просвечивает.
/// На Android, пока листают, стекло густеет, а размытие отдыхает: иначе телефон считает его заново каждый кадр.
class Glass extends StatefulWidget {
  const Glass({required this.child, super.key});

  final Widget child;

  static bool rests = Platform.isAndroid;

  @override
  State<Glass> createState() => _GlassState();
}

class _GlassState extends State<Glass> with SingleTickerProviderStateMixin {
  static const _clear = 0.72, _dense = 0.95;

  late final _calm = Scope.of(context).calm;
  late final _density = AnimationController(vsync: this, duration: const Duration(milliseconds: 140));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _calm
      ..removeListener(_follow)
      ..addListener(_follow);
  }

  void _follow() {
    if (Glass.rests) unawaited(_calm.isBusy ? _density.forward() : _density.reverse());
  }

  @override
  void dispose() {
    _calm.removeListener(_follow);
    _density.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Look.of(context).background;
    return ClipRect(
      child: AnimatedBuilder(
        animation: _density,
        builder: (_, child) => BackdropFilter(
          enabled: !_density.isCompleted,
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: ColoredBox(
            color: color.withValues(alpha: lerpDouble(_clear, _dense, _density.value)),
            child: child,
          ),
        ),
        child: widget.child,
      ),
    );
  }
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
