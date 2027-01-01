import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../look/dialogs.dart';
import '../look/look.dart';
import '../look/press.dart';
import 'remark.dart';
import 'talk_options.dart';
import 'talker.dart';

/// Сказанное и перевод; новое внизу.
class TalkFeed extends StatelessWidget {
  const TalkFeed(this._talker, {super.key});

  final Talker _talker;

  static const _hints = {
    TalkMode.live: 'Телефон слушает лекцию, фильм или разговор рядом и пишет перевод. У каждого человека своя подпись.',
    TalkMode.pair:
        'Положите телефон между собой и говорите по очереди. Он сам поймёт, на каком языке сказано, и прочитает перевод. '
        'Если путает языки, нажмите кнопку своего языка.',
  };

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), remarks = _talker.remarks, draft = _talker.draft;
    if (remarks.isEmpty && draft == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            _hints[_talker.options.mode] ?? '',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, height: 1.4, color: look.secondary),
          ),
        ),
      );
    }
    final extra = draft == null ? 0 : 1;
    return ListView.builder(
      // Список растёт снизу: дочитываешь старое — новое не сдвигает.
      reverse: true,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      itemCount: remarks.length + extra,
      itemBuilder: (context, index) {
        if (index < extra) return _Words(who: draft!.who, text: draft.text, isMine: _isMine(draft.language));
        final remark = remarks[remarks.length - 1 - (index - extra)];
        return RemarkCard(remark, _talker, isMine: _isMine(remark.language));
      },
    );
  }

  bool _isMine(String language) => _talker.options.mode == TalkMode.pair && language == _talker.options.mine;
}

/// Цвет человека: одинаковый у подписи всё время разговора.
Color personColor(Look look, int who) {
  const dark = [
    Color(0xFF64B5F6), Color(0xFFFFB74D), Color(0xFF81C784), Color(0xFFF06292), //
    Color(0xFFBA68C8), Color(0xFF4DD0E1), Color(0xFFFFF176), Color(0xFFFF8A65),
  ];
  const light = [
    Color(0xFF1565C0), Color(0xFFB35900), Color(0xFF2E7D32), Color(0xFFC2185B), //
    Color(0xFF7B1FA2), Color(0xFF00707D), Color(0xFF7A6A00), Color(0xFFBF360C),
  ];
  return (look.isDark ? dark : light)[who % 8];
}

/// Сказанное за раз. Нажатие открывает действия.
class RemarkCard extends StatelessWidget {
  const RemarkCard(this.remark, this._talker, {this.isMine = false, this.record, super.key});

  final Remark remark;
  final Talker _talker;
  final bool isMine;

  /// Живой голос из истории; в идущем разговоре его место известно и так.
  final File? record;

  File? get _record => record ?? (remark.record == null ? null : _talker.tale?.recordOf(remark));

  Future<void> _act(BuildContext context) async {
    final record = _record, canSay = _talker.packs.canSay(remark.target) && remark.isTranslated;
    final act = await askBelow<VoidCallback>(
      context,
      title: remark.translation.isEmpty ? remark.original : remark.translation,
      isDangerous: false,
      choices: [
        if (canSay) ('Прочитать вслух', () => unawaited(_talker.repeat(remark))),
        if (record != null && record.existsSync())
          ('Послушать живой голос', () => unawaited(_talker.voice.play(record))),
        if (!remark.isNative) ('Скопировать перевод', () => _copy(remark.translation)),
        ('Скопировать оригинал', () => _copy(remark.original)),
      ],
    );
    act?.call();
  }

  static void _copy(String text) => unawaited(Clipboard.setData(ClipboardData(text: text)));

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), isLoud = _talker.voice.now == remark;
    return Press(
      onTap: () => unawaited(_act(context)),
      child: _Frame(
        isMine: isMine,
        border: isLoud ? look.accent : null,
        children: [
          for (final (index, part) in remark.parts.indexed) ...[
            if (index > 0) const SizedBox(height: 10),
            if (part.who case final who?) _Person(who),
            if (!remark.isNative) Text(part.text, style: TextStyle(fontSize: 14, height: 1.3, color: look.secondary)),
            Text(
              remark.isNative ? part.text : part.translated ?? (remark.failures > 1 ? 'Перевести не вышло' : '…'),
              style: TextStyle(fontSize: 18, height: 1.35, color: look.primary),
            ),
          ],
        ],
      ),
    );
  }
}

/// Фраза, которую ещё говорят.
class _Words extends StatelessWidget {
  const _Words({required this.who, required this.text, required this.isMine});

  final int? who;
  final String text;
  final bool isMine;

  @override
  Widget build(BuildContext context) => _Frame(
    isMine: isMine,
    children: [
      if (who case final who?) _Person(who),
      Text(text, style: TextStyle(fontSize: 16, height: 1.35, color: Look.of(context).secondary)),
    ],
  );
}

class _Person extends StatelessWidget {
  const _Person(this.who);

  final int who;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 3),
    child: Text(
      'Голос ${who + 1}',
      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: personColor(Look.of(context), who)),
    ),
  );
}

class _Frame extends StatelessWidget {
  const _Frame({required this.isMine, required this.children, this.border});

  final bool isMine;
  final List<Widget> children;
  final Color? border;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Align(
      alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: EdgeInsets.fromLTRB(isMine ? 36 : 0, 5, isMine ? 0 : 36, 5),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: look.chip,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: border ?? look.chip, width: 1.5),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}
