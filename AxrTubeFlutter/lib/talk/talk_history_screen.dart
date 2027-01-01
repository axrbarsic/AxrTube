import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/services.dart';
import '../home/chrome.dart';
import '../look/dialogs.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../settings/rows.dart';
import 'talk_feed.dart';
import 'talk_options.dart';
import 'talk_shelf.dart';

/// Прошлые разговоры и переводы.
class TalkHistoryScreen extends StatelessWidget {
  const TalkHistoryScreen({super.key});

  static String _when(DateTime at) {
    String two(int number) => '$number'.padLeft(2, '0');
    return '${two(at.day)}.${two(at.month)}.${at.year}, ${two(at.hour)}:${two(at.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), talker = services.talk!.talker, shelf = talker.shelf, look = Look.of(context);
    return SubPage(
      title: 'История переводов',
      builder: (context, insets) => ListenableBuilder(
        listenable: shelf,
        builder: (context, _) {
          final tales = shelf.all;
          if (tales.isEmpty) {
            return Center(
              child: Text('Здесь появятся ваши переводы', style: TextStyle(fontSize: 16, color: look.secondary)),
            );
          }
          return ListView(
            padding: insets.copyWith(bottom: insets.bottom + 24),
            children: [
              SettingsSection(
                children: [
                  for (final tale in tales)
                    SettingsRow(
                      icon: switch (tale.mode) {
                        TalkMode.live => Icons.hearing,
                        TalkMode.pair => Icons.forum_outlined,
                        TalkMode.text => Icons.notes,
                      },
                      title: _short(tale.title),
                      note: '${tale.mode.title}, ${_when(tale.began)}',
                      onTap: () => services.pages.open(_TaleScreen(tale, _when(tale.began))),
                    ),
                ],
              ),
              SettingsSection(
                children: [
                  ActionRow(
                    title: 'Очистить историю',
                    icon: Icons.delete_outline,
                    isDangerous: true,
                    onTap: talker.isIdle ? () => unawaited(_clear(context, shelf)) : null,
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  static String _short(String text) => text.length <= 80 ? text : '${text.substring(0, 80).trimRight()}…';

  static Future<void> _clear(BuildContext context, TalkShelf shelf) async {
    final isSure = await askBelow<bool>(
      context,
      title: 'Удалить все переводы вместе с записями голоса? Вернуть их не выйдет.',
      choices: [('Удалить всё', true)],
    );
    if (isSure ?? false) shelf.clear();
  }
}

/// Один разговор целиком.
class _TaleScreen extends StatelessWidget {
  const _TaleScreen(this._tale, this._when);

  final TalkTale _tale;
  final String _when;

  Future<void> _remove(BuildContext context, TalkShelf shelf) async {
    final pages = Navigator.of(context);
    final isSure = await askBelow<bool>(context, title: 'Удалить этот разговор?', choices: [('Удалить', true)]);
    if (!(isSure ?? false)) return;
    shelf.remove(_tale);
    pages.pop();
  }

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), talker = services.talk!.talker, look = Look.of(context);
    return SubPage(
      title: _when,
      actions: [
        IconPress(
          Icons.copy,
          label: 'Скопировать весь разговор',
          color: look.primary,
          onTap: () {
            unawaited(Clipboard.setData(ClipboardData(text: _tale.text)));
            services.toasts.show('Скопировано');
          },
        ),
        IconPress(
          Icons.delete_outline,
          label: 'Удалить разговор',
          color: look.primary,
          onTap: () => unawaited(_remove(context, talker.shelf)),
        ),
        const SizedBox(width: 6),
      ],
      builder: (context, insets) => ListenableBuilder(
        listenable: talker,
        builder: (context, _) => ListView.builder(
          padding: EdgeInsets.fromLTRB(16, 8, 16, insets.bottom + 24),
          itemCount: _tale.remarks.length,
          itemBuilder: (context, index) {
            final remark = _tale.remarks[index];
            return RemarkCard(
              remark,
              talker,
              isMine: _tale.mode == TalkMode.pair && remark.language == talker.options.mine,
              record: remark.record == null ? null : _tale.recordOf(remark),
            );
          },
        ),
      ),
    );
  }
}
