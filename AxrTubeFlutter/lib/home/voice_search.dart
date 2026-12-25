import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../core/device.dart';
import '../look/look.dart';
import '../look/press.dart';

enum VoicePhase { idle, asking, listening, ready, denied, failed }

/// Один разговор с микрофоном: разрешение, распознавание и отправка после паузы.
class VoiceSearch extends ChangeNotifier {
  VoiceSearch(this._device, {required this._onQuery});

  /// Помолчали столько — запрос уходит сам.
  static const silence = Duration(milliseconds: 1400);

  final Device _device;
  final ValueChanged<String?> _onQuery;
  StreamSubscription<VoiceNews>? _hearing;
  Timer? _submit;
  VoicePhase phase = VoicePhase.idle;
  String text = '';

  bool get canFinish => phase == VoicePhase.listening || phase == VoicePhase.ready;

  void start() {
    _stop();
    text = '';
    _set(VoicePhase.asking);
    _hearing = _device.voice().listen(_heard, onError: (_) => _end(VoicePhase.failed));
  }

  void finish() {
    if (!canFinish) return;
    final query = text.trim();
    _end(VoicePhase.idle);
    _onQuery(query.isEmpty ? null : query);
  }

  void _heard(VoiceNews news) {
    if (news.text case final heard? when heard != text) {
      text = heard;
      _submit?.cancel();
      if (heard.trim().isNotEmpty) _submit = Timer(silence, finish);
      notifyListeners();
    }
    switch (news.state) {
      case VoiceState.listening:
        _set(VoicePhase.listening);
      case VoiceState.denied:
        _end(VoicePhase.denied);
      // Услышанное остаётся на экране до отправки, микрофон уже выключен.
      case VoiceState.finished || VoiceState.failed when text.trim().isNotEmpty:
        unawaited(_hearing?.cancel());
        _hearing = null;
        _set(VoicePhase.ready);
      case VoiceState.finished:
        _end(VoicePhase.idle);
      case VoiceState.failed:
        _end(VoicePhase.failed);
      case null:
    }
  }

  void _set(VoicePhase now) {
    phase = now;
    notifyListeners();
  }

  void _stop() {
    _submit?.cancel();
    unawaited(_hearing?.cancel());
    _hearing = null;
  }

  void _end(VoicePhase now) {
    _stop();
    text = '';
    _set(now);
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }
}

/// Экран «Говорите…»; возвращает запрос или `null`.
Future<String?> openVoiceSearch(BuildContext context) => showModalBottomSheet<String>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => const _VoiceSheet(),
);

class _VoiceSheet extends StatefulWidget {
  const _VoiceSheet();

  @override
  State<_VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends State<_VoiceSheet> {
  late final _search = VoiceSearch(Scope.of(context).device, onQuery: _close);
  late final _life = AppLifecycleListener(onPause: () => _close(null));

  @override
  void initState() {
    super.initState();
    _life;
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _search.start() : null);
  }

  void _close(String? query) {
    if (mounted) Navigator.of(context).pop(query);
  }

  @override
  void dispose() {
    _life.dispose();
    _search.dispose();
    super.dispose();
  }

  String get _headline => switch (_search.phase) {
    VoicePhase.asking => 'Подключаем микрофон…',
    VoicePhase.denied => 'Разрешите доступ к микрофону в настройках телефона',
    VoicePhase.failed => 'Распознавание речи сейчас недоступно',
    _ => _search.text.isEmpty ? 'Говорите…' : _search.text,
  };

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.9,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ListenableBuilder(
          listenable: _search,
          builder: (_, _) => Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: IconPress(
                  Icons.close,
                  label: 'Закрыть',
                  side: 44,
                  color: look.primary,
                  onTap: () => _close(null),
                ),
              ),
              const SizedBox(height: 28),
              Container(
                constraints: const BoxConstraints(minHeight: 90),
                padding: const EdgeInsets.symmetric(horizontal: 24),
                alignment: Alignment.topCenter,
                child: Text(
                  _headline,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w500, color: look.primary),
                ),
              ),
              const Spacer(),
              Press(
                label: _search.canFinish ? 'Закончить' : 'Говорить',
                onTap: () => switch (_search.phase) {
                  VoicePhase.asking => null,
                  _ when _search.canFinish => _search.finish(),
                  _ => _search.start(),
                },
                child: CircleAvatar(
                  radius: 42,
                  backgroundColor: _search.phase == VoicePhase.listening ? Look.brandRed : look.secondary,
                  child: const Icon(Icons.mic, size: 38, color: Colors.white),
                ),
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}
