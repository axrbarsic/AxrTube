import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../dub/voices.dart';
import '../look/look.dart';
import '../player/playback_view.dart';
import '../settings/rows.dart';
import '../talk/talker.dart';

/// Выбор голоса: нажали — голос сразу представился и остался выбранным.
class VoicePicker extends StatefulWidget {
  const VoicePicker({super.key});

  static const sample = 'Привет! Вот так я буду читать вам переводы и тексты.';

  @override
  State<VoicePicker> createState() => _VoicePickerState();
}

class _VoicePickerState extends State<VoicePicker> {
  late final Services _services = Scope.of(context);
  bool _isOpen = false;

  /// Кто сейчас говорит или готовится.
  int? _now;

  /// Ролик остановили мы: после пробы он пойдёт дальше.
  String? _paused;

  Talker? get _talker => _services.talk?.talker;
  bool get _canPlay => (_talker?.isIdle ?? false) && (_services.dub?.pack.isReady ?? false);

  Future<void> _choose(int voice) async {
    final wasNow = _now == voice;
    _services.settings.voice = voice;
    if (!_canPlay) return;
    if (wasNow) return _hush();
    final playback = _services.playback, talker = _talker!;
    if (playback.state.value.isPlaying) {
      _paused = playback.current?.id;
      unawaited(playback.pause());
    }
    setState(() => _now = voice);
    final isSaid = await talker.voice.sample(VoicePicker.sample, voice);
    // Уже слушают другой голос или ушли с экрана.
    if (!mounted || _now != voice) return;
    setState(() => _now = null);
    if (!isSaid) _services.toasts.show('Голос не прозвучал. Попробуйте ещё раз');
    _resume();
  }

  void _hush() {
    _talker?.voice.hush();
    setState(() => _now = null);
    _resume();
  }

  void _resume() {
    final playback = _services.playback, paused = _paused;
    _paused = null;
    if (paused == null || playback.current?.id != paused || playback.state.value.isPlaying) return;
    unawaited(playback.player.toggle());
  }

  @override
  void dispose() {
    if (_talker?.isIdle ?? false) _talker!.voice.rest();
    _resume();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_services.settings, _services.dub?.pack, _talker]),
    builder: (context, _) => _list(context),
  );

  Widget _list(BuildContext context) {
    final look = Look.of(context), chosen = _services.settings.voice;
    return Column(
      children: [
        SettingsRow(
          title: 'Голос',
          note: _isOpen
              ? (_canPlay ? 'Нажмите на голос, чтобы его услышать' : 'Послушать можно, когда голос скачан')
              : null,
          onTap: () => setState(() => _isOpen = !_isOpen),
          trailing: Row(
            spacing: 4,
            children: [
              Text(Voices.titles[chosen] ?? '', style: TextStyle(fontSize: 17, color: look.secondary)),
              Icon(_isOpen ? Icons.expand_less : Icons.expand_more, size: 20, color: look.secondary),
            ],
          ),
        ),
        if (_isOpen)
          for (final MapEntry(key: voice, value: title) in Voices.titles.entries) ...[
            Divider(height: 0.5, thickness: 0.5, indent: 16, color: look.divider),
            SettingsRow(
              title: title,
              icon: _now == voice ? Icons.graphic_eq : Icons.play_arrow,
              iconColor: _now == voice ? look.accent : look.secondary,
              onTap: () => unawaited(_choose(voice)),
              trailing: Icon(Icons.check, size: 20, color: voice == chosen ? look.accent : Colors.transparent),
            ),
          ],
      ],
    );
  }
}
