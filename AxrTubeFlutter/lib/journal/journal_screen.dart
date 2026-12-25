import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../home/chrome.dart';
import '../look/dialogs.dart';
import '../look/look.dart';
import '../settings/rows.dart';
import 'journal.dart';
import 'journal_record.dart';

/// «Журнал»: что пошло не так за последние дни.
class JournalScreen extends StatefulWidget {
  const JournalScreen({super.key});

  @override
  State<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends State<JournalScreen> {
  late List<JournalRecord> _problems = _read();

  List<JournalRecord> _read() => Journal.shared?.problems() ?? const [];
  void _reload() => setState(() => _problems = _read());

  Future<void> _mark() async {
    final note = await askForText(
      context,
      title: 'Что случилось?',
      note: 'Отметка встанет в журнал рядом с тем, что происходило в эту минуту.',
      hint: 'Несколько слов',
      action: 'Записать',
    );
    if (note == null || !mounted) return;
    Journal.shared?.add(JournalLevel.mark, 'User', note.isEmpty ? 'отмечено без описания' : note);
    _reload();
  }

  Future<void> _clear() async {
    final isSure = await askBelow<bool>(context, title: 'Очистить журнал?', choices: const [('Очистить', true)]);
    if (isSure != true || !mounted) return;
    Journal.shared?.clear();
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final files = [for (final file in Journal.shared?.files ?? const []) file.path as String];
    return SubPage(
      title: 'Журнал',
      builder: (context, insets) => ListView(
        padding: insets,
        children: [
          SettingsSection(
            note:
                'Приложение само записывает сбои, замирания экрана, отказы сети и загрузок. Записи хранятся 14 дней '
                'на этом телефоне. В них нет паролей и ключей, но есть номера открытых роликов.',
            children: [
              ActionRow(title: 'Отметить проблему', icon: Icons.flag_outlined, onTap: () => unawaited(_mark())),
              ActionRow(
                title: 'Поделиться журналом',
                icon: Icons.ios_share,
                onTap: files.isEmpty ? null : () => unawaited(Scope.of(context).device.shareFiles(files)),
              ),
              ActionRow(
                title: 'Очистить журнал',
                icon: Icons.delete_outline,
                isDangerous: true,
                onTap: () => unawaited(_clear()),
              ),
            ],
          ),
          SettingsSection(
            title: 'Последние ошибки',
            children: [
              if (_problems.isEmpty) const SettingsRow(title: 'Ошибок не записано'),
              for (final record in _problems) _Row(record),
            ],
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.record);

  final JournalRecord record;

  @override
  Widget build(BuildContext context) {
    final small = TextStyle(fontSize: 12, color: Look.of(context).secondary), at = record.at.toLocal();
    String two(int value) => '$value'.padLeft(2, '0');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('${two(at.day)}.${two(at.month)}, ${two(at.hour)}:${two(at.minute)}', style: small),
              Text(record.area, style: small),
            ],
          ),
          SelectableText(
            '${record.text}${record.times == null ? '' : ' (ещё ${record.times})'}',
            style: const TextStyle(fontSize: 13),
          ),
        ],
      ),
    );
  }
}
