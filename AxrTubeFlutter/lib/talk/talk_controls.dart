import 'package:flutter/material.dart';

import '../look/look.dart';
import '../look/press.dart';
import '../look/touch.dart';
import 'talk_options.dart';
import 'talk_packs.dart';
import 'talker.dart';

/// Низ экрана: что происходит, кнопка микрофона и чтение вслух. Высота всегда одна: надписи не прыгают.
class TalkControls extends StatelessWidget {
  const TalkControls(this._talker, {required this.onListen, required this.bottom, super.key});

  final Talker _talker;

  /// Начать слушать. Язык — если человек сам сказал, на каком будет говорить.
  final ValueChanged<String?> onListen;
  final double bottom;

  static String _say(Talker talker) {
    final only = talker.only;
    return switch (talker.state) {
      TalkState.idle when talker.voice.now != null => 'Читаю перевод',
      TalkState.idle => 'Нажмите и говорите',
      TalkState.fetching => switch (talker.packs.part) {
        final part? => 'Скачиваю, один раз: ${(part * 100).floor()}%',
        null => 'Готовлюсь…',
      },
      TalkState.starting => 'Включаю микрофон…',
      TalkState.listening when talker.voice.now != null && !talker.options.hasHeadphones => 'Читаю перевод, подождите',
      TalkState.listening when only != null => 'Слушаю: ${TalkPacks.nameOf(only).toLowerCase()}',
      TalkState.listening => talker.knowsPeople ? 'Слушаю, различаю голоса' : 'Слушаю',
      TalkState.finishing => 'Дослушиваю…',
    };
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), options = _talker.options, isPair = options.mode == TalkMode.pair;
    return Container(
      padding: EdgeInsets.fromLTRB(16, 10, 16, 12 + bottom),
      decoration: BoxDecoration(
        color: look.background,
        border: Border(top: BorderSide(color: look.divider, width: 0.5)),
      ),
      child: Column(
        children: [
          Text(_say(_talker), maxLines: 1, style: TextStyle(fontSize: 14, color: look.secondary)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: isPair ? _side(look, options.mine) : Align(alignment: Alignment.centerLeft, child: _aloud(look)),
              ),
              _Microphone(_talker, onTap: _talker.isIdle ? () => onListen(null) : _talker.stop),
              Expanded(child: isPair ? _side(look, options.other) : const SizedBox()),
            ],
          ),
        ],
      ),
    );
  }

  /// Говорить будет этот человек: язык угадывать не надо.
  Widget _side(Look look, String language) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: Press(
      touch: Touch.act,
      label: 'Слушать только ${TalkPacks.nameOf(language).toLowerCase()}',
      onTap: _talker.isIdle ? () => onListen(language) : null,
      child: Container(
        height: 44,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(22)),
        child: Text(
          TalkPacks.nameOf(language),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14, color: _talker.isIdle ? look.primary : look.secondary),
        ),
      ),
    ),
  );

  Widget _aloud(Look look) {
    final options = _talker.options, isOn = options.isAloud;
    return IconPress(
      isOn ? Icons.volume_up : Icons.volume_off_outlined,
      label: isOn ? 'Не читать перевод вслух' : 'Читать перевод вслух',
      color: isOn ? look.accent : look.secondary,
      size: 26,
      touch: Touch.act,
      onTap: () => options.isAloud = !isOn,
    );
  }
}

/// Круглая кнопка. Кольцо вокруг неё дышит в такт голосу.
class _Microphone extends StatelessWidget {
  const _Microphone(this._talker, {required this.onTap});

  static const _side = 72.0, _room = 96.0;

  final Talker _talker;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), isOn = _talker.state == TalkState.listening;
    final isWaiting = switch (_talker.state) {
      TalkState.fetching || TalkState.starting || TalkState.finishing => true,
      TalkState.idle || TalkState.listening => false,
    };
    return SizedBox.square(
      dimension: _room,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ValueListenableBuilder(
            valueListenable: _talker.level,
            builder: (context, level, _) => AnimatedContainer(
              duration: const Duration(milliseconds: 110),
              width: _side + (_room - _side) * level,
              height: _side + (_room - _side) * level,
              decoration: BoxDecoration(shape: BoxShape.circle, color: look.accent.withValues(alpha: 0.28)),
            ),
          ),
          Press(
            touch: Touch.act,
            label: _talker.isIdle ? 'Слушать' : 'Остановить',
            onTap: onTap,
            child: Container(
              width: _side,
              height: _side,
              decoration: BoxDecoration(shape: BoxShape.circle, color: isOn ? Look.brandRed : look.accent),
              child: Icon(
                _talker.isIdle ? Icons.mic : Icons.stop_rounded,
                size: 34,
                color: isOn || !look.isMatrix ? Colors.white : look.chipSelectedText,
              ),
            ),
          ),
          if (isWaiting)
            IgnorePointer(
              child: SizedBox.square(
                dimension: _side + 8,
                child: CircularProgressIndicator(value: _talker.packs.part, color: Look.cached, strokeWidth: 3),
              ),
            ),
        ],
      ),
    );
  }
}
