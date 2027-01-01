import 'package:flutter/material.dart';

import 'look.dart';

/// Вопрос снизу экрана, как на iPhone: одно или несколько действий и «Отмена».
Future<T?> askBelow<T>(
  BuildContext context, {
  required String title,
  required List<(String, T)> choices,
  String? note,
  String cancel = 'Отмена',
  bool isDangerous = true,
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
              for (final (text, value) in choices)
                button(text, isDangerous ? const Color(0xFFFF453A) : look.accent, value: value),
            ]),
            group([button(cancel, look.accent, weight: FontWeight.w600)]),
          ],
        ),
      ),
    );
  },
);

/// Окно с одной строкой ввода; `null` — человек передумал.
Future<String?> askForText(
  BuildContext context, {
  required String title,
  required String action,
  String? note,
  String? hint,
}) async {
  final text = TextEditingController();
  final answer = await showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          if (note != null) Text(note),
          TextField(
            controller: text,
            autofocus: true,
            decoration: InputDecoration(hintText: hint),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialog).pop(), child: const Text('Отмена')),
        TextButton(onPressed: () => Navigator.of(dialog).pop(text.text.trim()), child: Text(action)),
      ],
    ),
  );
  // Окно ещё закрывается и держит поле ввода.
  Future<void>.delayed(const Duration(seconds: 1), text.dispose).ignore();
  return answer;
}
