import 'package:flutter/material.dart';

import 'look.dart';

/// Вопрос снизу экрана, как на iPhone: одно или несколько действий и «Отмена».
Future<T?> askBelow<T>(
  BuildContext context, {
  required String title,
  required List<(String, T)> choices,
  String? note,
  String cancel = 'Отмена',
}) => showModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (sheet) {
    final look = Look.of(sheet);
    Widget button(String text, Color color, {T? value, FontWeight weight = FontWeight.w400}) => InkWell(
      onTap: () => Navigator.of(sheet).pop(value),
      child: SizedBox(
        height: 56,
        child: Center(
          child: Text(
            text,
            style: TextStyle(fontSize: 18, color: color, fontWeight: weight),
          ),
        ),
      ),
    );
    Widget group(List<Widget> rows) => Material(
      color: look.isDark ? const Color(0xFF252525) : const Color(0xFFF7F7F7),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (index, row) in rows.indexed) ...[if (index > 0) const Divider(height: 0.5, thickness: 0.5), row],
        ],
      ),
    );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            group([
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  spacing: 6,
                  children: [
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: look.secondary),
                    ),
                    if (note != null)
                      Text(
                        note,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: look.secondary),
                      ),
                  ],
                ),
              ),
              for (final (text, value) in choices) button(text, const Color(0xFFFF453A), value: value),
            ]),
            group([button(cancel, look.accent, weight: FontWeight.w600)]),
          ],
        ),
      ),
    );
  },
);
