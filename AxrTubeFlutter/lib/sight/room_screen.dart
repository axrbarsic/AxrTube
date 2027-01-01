import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../dub/voice_pack.dart';
import '../effects/effect_channel.dart';
import '../effects/effect_view.dart';
import '../speech/packs_section.dart';
import '../speech/speech_packs.dart';
import 'sight_pack.dart';

/// Комната через камеру из зелёных знаков. Ролик под ней играет дальше, и знаки дышат в такт.
void openRoom(BuildContext context) => unawaited(
  Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const RoomScreen())),
);

class RoomScreen extends StatefulWidget {
  const RoomScreen({super.key});

  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> {
  late final Services _services = Scope.of(context);
  late final SpeechPacks _packs = _services.dub!.packs;
  late final VoicePack _pack = _packs.sight!;
  Effect? _effect;
  bool _isFront = false, _hasFailed = false;
  String _state = '';

  @override
  void initState() {
    super.initState();
    _pack.addListener(_tell);
  }

  @override
  void dispose() {
    _pack.removeListener(_tell);
    super.dispose();
  }

  (String?, bool)? _told;

  /// Рассказывает эффекту о камере и нейросети, но только новое: закачка напоминает о себе каждый процент.
  void _tell() {
    final news = (sightModel(_pack), _isFront);
    if (_effect == null || news == _told) return;
    _told = news;
    _effect!.tell({'model': news.$1, 'isFront': news.$2});
  }

  void _ready(Effect effect) {
    _effect = effect..onRoom = (state) => mounted ? setState(() => _state = state) : null;
    _told = null;
    _tell();
  }

  void _turn() {
    setState(() => _isFront = !_isFront);
    _tell();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF030B07),
    body: Stack(
      fit: StackFit.expand,
      children: [
        if (!_hasFailed)
          ValueListenableBuilder(
            valueListenable: _services.playback.state,
            builder: (context, state, _) => EffectView(
              kind: 'room',
              isPlaying: state.isPlaying,
              takesTouches: true,
              onReady: _ready,
              onFailed: () => setState(() => _hasFailed = true),
            ),
          ),
        SafeArea(
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _Round(icon: Icons.close, label: 'Закрыть', onTap: () => Navigator.of(context).pop()),
                  _Round(icon: Icons.cameraswitch_outlined, label: 'Другая камера', onTap: _turn),
                ],
              ),
              const Spacer(),
              ListenableBuilder(listenable: _packs, builder: (context, _) => _hint()),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _hint() {
    if (_hasFailed) return const _Hint('Не получилось нарисовать. Закройте и откройте ещё раз');
    if (_state == 'denied') {
      return _Hint(
        'Нет доступа к камере',
        action: 'Разрешить в настройках',
        onTap: () => unawaited(_services.device.openPage(Uri.parse('app-settings:'))),
      );
    }
    if (_state == 'blind') return const _Hint('Камера не включилась. Закройте и откройте ещё раз');
    if (_pack.part case final part?) return _Hint('Скачиваю объём: ${(part * 100).floor()}%');
    if (!_pack.isReady) {
      final size = megabytes(_pack.missing);
      return _Hint(
        _packs.isFailed(SpeechPart.sight) ? 'Связь прервалась' : 'Пока картинка почти плоская',
        action: _packs.isFailed(SpeechPart.sight) ? 'Продолжить, $size' : 'Скачать объём, $size',
        onTap: () => unawaited(_packs.fetch(SpeechPart.sight)),
      );
    }
    return switch (_state) {
      'preparing' => const _Hint('Готовлю объём. В первый раз это дольше'),
      'broken' => const _Hint('Объём не включился. Закройте и откройте ещё раз'),
      _ => const SizedBox.shrink(),
    };
  }
}

class _Round extends StatelessWidget {
  const _Round({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(8),
    child: IconButton(
      icon: Icon(icon, size: 24, color: Colors.white),
      tooltip: label,
      style: IconButton.styleFrom(backgroundColor: const Color(0xB3000000), fixedSize: const Size.square(48)),
      onPressed: onTap,
    ),
  );
}

/// Одна строка внизу и, если надо, кнопка под ней.
class _Hint extends StatelessWidget {
  const _Hint(this.text, {this.action, this.onTap});

  final String text;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.all(16),
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
    decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(18)),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 15, color: Colors.white),
        ),
        if (action case final action?)
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF4FFF94),
              foregroundColor: Colors.black,
              minimumSize: const Size(0, 48),
            ),
            onPressed: onTap,
            child: Text(action),
          ),
      ],
    ),
  );
}
