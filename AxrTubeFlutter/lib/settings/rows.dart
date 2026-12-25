import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../look/look.dart';

/// Группа строк настроек: заголовок, карточка со скруглением и пояснение под ней.
class SettingsSection extends StatelessWidget {
  const SettingsSection({required this.children, this.title, this.note, super.key});

  final String? title, note;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), small = TextStyle(fontSize: 13, color: look.secondary);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title case final title?)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 7),
              child: Text(title, style: small),
            ),
          Material(
            color: look.chip,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (index, row) in children.indexed) ...[
                  if (index > 0) Divider(height: 0.5, thickness: 0.5, indent: 16, color: look.divider),
                  row,
                ],
              ],
            ),
          ),
          if (note case final note?)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 7, 16, 0),
              child: Text(note, style: small),
            ),
        ],
      ),
    );
  }
}

/// Общая строка: слева название с пояснением, справа значение или переключатель.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    required this.title,
    this.note,
    this.icon,
    this.trailing,
    this.onTap,
    this.color,
    this.iconColor,
    super.key,
  });

  final String title;
  final String? note;
  final IconData? icon;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? color, iconColor;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 46),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        child: Row(
          spacing: 12,
          children: [
            if (icon != null) Icon(icon, size: 21, color: iconColor ?? color ?? look.primary),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 4,
                children: [
                  Text(title, style: TextStyle(fontSize: 17, color: color ?? look.primary)),
                  if (note case final note?) Text(note, style: TextStyle(fontSize: 13, color: look.secondary)),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

class SwitchRow extends StatelessWidget {
  const SwitchRow({
    required this.title,
    required this.value,
    required this.onChanged,
    this.note,
    this.icon,
    this.color,
    super.key,
  });

  final String title;
  final String? note;
  final IconData? icon;
  final bool value;
  final ValueChanged<bool> onChanged;

  /// Цвет включённого переключателя; обычно зелёный.
  final Color? color;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: SettingsRow(
      title: title,
      note: note,
      icon: icon,
      onTap: () => onChanged(!value),
      trailing: CupertinoSwitch(value: value, onChanged: onChanged, activeTrackColor: color ?? const Color(0xFF34C759)),
    ),
  );
}

/// Выбор одного значения из списка в маленьком меню.
class ChoiceRow<T extends Object> extends StatelessWidget {
  const ChoiceRow({
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
    this.dot,
    super.key,
  });

  final String title;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  /// Цветная точка перед названием.
  final Color? dot;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return PopupMenuButton<T>(
      tooltip: title,
      initialValue: value,
      onSelected: onChanged,
      position: PopupMenuPosition.under,
      constraints: const BoxConstraints(minWidth: 220),
      offset: Offset(MediaQuery.sizeOf(context).width, 0),
      color: look.elevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      itemBuilder: (_) => [
        for (final MapEntry(:key, value: text) in options.entries)
          PopupMenuItem(
            value: key,
            child: Row(
              spacing: 10,
              children: [
                Icon(Icons.check, size: 19, color: key == value ? look.primary : Colors.transparent),
                Flexible(
                  child: Text(text, style: TextStyle(fontSize: 16, color: look.primary)),
                ),
              ],
            ),
          ),
      ],
      child: SettingsRow(
        title: title,
        icon: dot == null ? null : Icons.circle,
        iconColor: dot,
        trailing: Row(
          spacing: 4,
          children: [
            Text(options[value] ?? '', style: TextStyle(fontSize: 17, color: look.secondary)),
            Icon(Icons.unfold_more, size: 17, color: look.secondary),
          ],
        ),
      ),
    );
  }
}

/// Строка-кнопка.
class ActionRow extends StatelessWidget {
  const ActionRow({required this.title, required this.onTap, this.isDangerous = false, this.icon, super.key});

  final String title;
  final VoidCallback? onTap;
  final bool isDangerous;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), color = isDangerous ? const Color(0xFFFF453A) : look.accent;
    return SettingsRow(title: title, icon: icon, onTap: onTap, color: onTap == null ? look.secondary : color);
  }
}

/// Строка, ведущая на другую страницу.
class LinkRow extends StatelessWidget {
  const LinkRow({required this.title, required this.onTap, this.value, super.key});

  final String title;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return SettingsRow(
      title: title,
      onTap: onTap,
      trailing: Row(
        spacing: 4,
        children: [
          if (value case final value?) Text(value, style: TextStyle(fontSize: 17, color: look.secondary)),
          Icon(Icons.chevron_right, size: 21, color: look.secondary),
        ],
      ),
    );
  }
}
