import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/services.dart';
import '../dub/phrases.dart';
import '../dub/voices.dart';
import '../home/chrome.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../player/playback_view.dart';
import '../settings/rows.dart';
import '../speech/speech_screen.dart';
import 'music/mood.dart';
import 'tale_cast.dart';
import 'tale_films.dart';
import 'tale_language.dart';
import 'tale_studio.dart';

/// «Текст в видео»: вставить текст, перевести, озвучить и получить квадратное видео с бегущей строкой.
class TaleScreen extends StatefulWidget {
  const TaleScreen({super.key});

  @override
  State<TaleScreen> createState() => _TaleScreenState();
}

class _TaleScreenState extends State<TaleScreen> {
  static final _targets = {
    '': 'Не переводить',
    ...taleLanguages,
    for (final MapEntry(:key, :value) in silentLanguages.entries) key: '$value, только текст',
  };
  static final _music = {
    'auto': 'По смыслу',
    'none': 'Без музыки',
    for (final mood in Mood.values) mood.name: mood.title,
  };

  late final Services _services = Scope.of(context);
  late final TaleStudio _studio = _services.tale!;
  late final _text = TextEditingController(text: _studio.text);

  @override
  void initState() {
    super.initState();
    // Подпись под полем и кнопки зависят от текста.
    WidgetsBinding.instance.addPostFrameCallback((_) => _text.addListener(_remember));
  }

  void _remember() {
    if (_text.text == _studio.text) return;
    setState(() => _studio.text = _text.text);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (text.trim().isEmpty) return _services.toasts.show('Сначала скопируйте текст');
    if (mounted) _text.text = text;
  }

  /// Стенограмма ролика, который сейчас открыт.
  Future<void> _fromVideo(String id) async {
    try {
      final phrases = Phrases.of(await _services.transcripts.of(id));
      if (mounted) _text.text = phrases.map((phrase) => phrase.text).join(' ');
    } on Exception {
      _services.toasts.show('У этого ролика нет стенограммы');
    }
  }

  Future<void> _translate() async {
    FocusScope.of(context).unfocus();
    final before = _text.text, done = await _studio.translate(before, _studio.target!);
    if (done == null) return;
    _studio.text = done;
    if (mounted) _text.text = done;
    _services.toasts.show('Переведено', action: ('Вернуть', () => _putBack(before)));
  }

  void _putBack(String text) {
    _studio.text = text;
    if (mounted) _text.text = text;
  }

  Future<void> _film() async {
    FocusScope.of(context).unfocus();
    final settings = _services.settings;
    await _studio.film(
      _text.text,
      speaker: settings.voice,
      target: _studio.target,
      music: settings.taleMusic,
      roles: TaleCast.voicesOf(_studio, settings),
    );
  }

  static String _left(Duration? left) => switch (left?.inSeconds) {
    null => '',
    < 60 => 'Этот шаг ещё меньше минуты. ',
    final seconds => 'Этот шаг ещё около ${(seconds / 60).ceil()} мин. ',
  };

  static String _stage(TaleStage stage) => switch (stage) {
    TaleStage.idle => '',
    TaleStage.fetchingLanguage => 'Скачиваю язык, один раз',
    TaleStage.translating => 'Перевожу',
    TaleStage.fetchingVoice => 'Скачиваю голос, один раз',
    TaleStage.speaking => 'Озвучиваю',
    TaleStage.scoring => 'Подбираю музыку',
    TaleStage.filming => 'Собираю видео',
  };

  @override
  Widget build(BuildContext context) => SubPage(
    title: 'Текст в видео',
    actions: [
      if (_services.dub != null)
        IconPress(
          Icons.tune,
          label: 'Голос и перевод',
          color: Look.of(context).primary,
          onTap: () => _services.pages.open(const SpeechScreen()),
        ),
      const SizedBox(width: 6),
    ],
    builder: (context, insets) => ListenableBuilder(
      listenable: Listenable.merge([_studio, _services.settings, _services.playback]),
      builder: (context, _) => ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: insets.copyWith(bottom: insets.bottom + 24),
        children: [_field(Look.of(context)), _choices(), TaleCast(_studio), _actions(), TaleFilms(_studio)],
      ),
    ),
  );

  Widget _field(Look look) {
    final video = _services.playback.current;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 10,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(14)),
            child: TextField(
              controller: _text,
              enabled: !_studio.isBusy,
              minLines: 7,
              maxLines: 12,
              style: TextStyle(fontSize: 16, height: 1.35, color: look.primary),
              decoration: InputDecoration(
                hintText: 'Стенограмма, статья или любой текст',
                hintStyle: TextStyle(color: look.secondary),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.all(14),
              ),
            ),
          ),
          if (!_studio.isBusy)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _chip(look, Icons.content_paste, 'Вставить', () => unawaited(_paste())),
                if (video != null && !_services.playback.isFilm)
                  _chip(look, Icons.subject, 'Из открытого ролика', () => unawaited(_fromVideo(video.id))),
                if (_studio.text.isNotEmpty) _chip(look, Icons.close, 'Очистить', _text.clear),
              ],
            ),
        ],
      ),
    );
  }

  Widget _chip(Look look, IconData icon, String title, VoidCallback onTap) => Press(
    onTap: onTap,
    child: Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(22)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 7,
        children: [
          Icon(icon, size: 18, color: look.primary),
          Text(title, style: TextStyle(fontSize: 15, color: look.primary)),
        ],
      ),
    ),
  );

  Widget _choices() => SettingsSection(
    children: [
      ChoiceRow(
        title: 'Перевести',
        value: _studio.target ?? '',
        options: _targets,
        onChanged: (code) => setState(() => _studio.target = code.isEmpty ? null : code),
      ),
      // Голос один на всё приложение: выбирают и слушают его на своей странице.
      LinkRow(
        title: 'Голос',
        value: Voices.titles[_services.settings.voice],
        onTap: () => _services.pages.open(const SpeechScreen()),
      ),
      ChoiceRow(
        title: 'Музыка',
        value: _services.settings.taleMusic,
        options: _music,
        onChanged: (music) => _services.settings.taleMusic = music,
      ),
    ],
  );

  Widget _actions() {
    final hasText = _studio.text.trim().isNotEmpty, target = _studio.target;
    final canSpeak = target == null || taleLanguages.containsKey(target);
    if (_studio.isBusy) {
      final part = _studio.part;
      return SettingsSection(
        note:
            'Приложение можно свернуть. Если оно закроется, работа продолжится с того же места, когда вы его откроете.',
        children: [
          SettingsRow(
            title: '${_stage(_studio.stage)}${part == null ? '…' : ': ${(part * 100).floor()}%'}',
            note:
                '${_studio.isYielding ? 'Сначала перевод ролика, потом продолжу. ' : _left(_studio.left)}'
                'Нажмите, чтобы остановить',
            onTap: _studio.stop,
            trailing: SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(value: part, color: Look.cached, strokeWidth: 3),
            ),
          ),
        ],
      );
    }
    if (_studio.isUnfinished) {
      return SettingsSection(
        title: 'Видео не закончено',
        note: _studio.problem ?? 'Сделанное сохранено, работа продолжится с того же места.',
        children: [
          ActionRow(title: 'Продолжить', icon: Icons.play_arrow, onTap: () => unawaited(_studio.resume())),
          ActionRow(title: 'Не продолжать, удалить', icon: Icons.close, isDangerous: true, onTap: _studio.forget),
        ],
      );
    }
    return SettingsSection(
      note: _studio.problem ?? _hint(canSpeak: canSpeak),
      children: [
        if (canSpeak)
          ActionRow(
            title: 'Сделать видео',
            icon: Icons.movie_creation_outlined,
            onTap: hasText ? () => unawaited(_film()) : null,
          ),
        if (target != null)
          ActionRow(
            title: 'Только перевести текст',
            icon: Icons.translate,
            onTap: hasText ? () => unawaited(_translate()) : null,
          ),
      ],
    );
  }

  String _hint({required bool canSpeak}) {
    final missing = _studio.missingVoice;
    if (!canSpeak) return 'На этом языке голос не читает, поэтому только текст.';
    return 'Квадратное видео: голос читает текст, а строка бежит за ним. Всё делает сам телефон.'
        '${missing > 0 ? ' В первый раз скачает голос, ${(missing / 1000000).round()} МБ.' : ''}';
  }
}
