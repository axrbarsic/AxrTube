import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../home/chrome.dart';
import '../look/dialogs.dart';
import '../look/look.dart';
import '../look/press.dart';
import 'talk_controls.dart';
import 'talk_feed.dart';
import 'talk_history_screen.dart';
import 'talk_languages.dart';
import 'talk_options.dart';
import 'talk_options_screen.dart';
import 'talk_typing.dart';
import 'talker.dart';

/// «Переводчик»: эфир, диалог на двух языках и перевод текста. Всё на самом телефоне.
class TalkScreen extends StatefulWidget {
  const TalkScreen({super.key});

  @override
  State<TalkScreen> createState() => _TalkScreenState();
}

class _TalkScreenState extends State<TalkScreen> with WidgetsBindingObserver {
  late final Services _services = Scope.of(context);
  late final Talker _talker = _services.talk!.talker;
  TalkOptions get _options => _talker.options;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// Свёрнутому приложению Android микрофон не даёт.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _talker.leave();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Ушли на другую вкладку: слушать там незачем.
    if (!TickerMode.valuesOf(context).enabled && !_talker.isIdle) scheduleMicrotask(_talker.stop);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final talker = _talker;
    scheduleMicrotask(talker.leave);
    super.dispose();
  }

  Future<void> _listen({String? only, void Function(String text)? dictation}) async {
    final missing = _talker.packs.missing(only: only, isDictation: dictation != null);
    if (missing > 0) {
      final isSure = await askBelow<bool>(
        context,
        title: 'Скачать всё нужное? ${(missing / 1000000).ceil()} МБ, один раз. Потом работает без интернета.',
        choices: [('Скачать и начать', true)],
        cancel: 'Не сейчас',
        isDangerous: false,
      );
      if (!(isSure ?? false)) return;
    }
    await _talker.start(only: only, dictation: dictation);
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return SubPage(
      title: 'Переводчик',
      actions: [
        IconPress(
          Icons.history,
          label: 'История',
          color: look.primary,
          onTap: () => _services.pages.open(const TalkHistoryScreen()),
        ),
        IconPress(
          Icons.tune,
          label: 'Настройки переводчика',
          color: look.primary,
          onTap: () => _services.pages.open(const TalkOptionsScreen()),
        ),
        const SizedBox(width: 6),
      ],
      builder: (context, insets) => ListenableBuilder(
        listenable: _talker,
        builder: (context, _) => Column(
          children: [
            TalkModes(value: _options.mode, onChanged: _talker.isIdle ? _talker.turn : null),
            TalkLanguages(_talker),
            Expanded(
              child: _options.mode == TalkMode.text
                  ? TalkTyping(
                      _services.talk!,
                      insets: insets,
                      onDictate: (put) => _listen(
                        only: _options.from == TalkOptions.auto ? _options.mine : _options.from,
                        dictation: put,
                      ),
                    )
                  : Column(
                      children: [
                        Expanded(child: TalkFeed(_talker)),
                        TalkControls(
                          _talker,
                          onListen: (only) => unawaited(_listen(only: only)),
                          bottom: insets.bottom,
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
