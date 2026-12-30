import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../journal/journal.dart';
import '../journal/journal_record.dart';
import '../look/look.dart';
import '../look/native_view.dart';
import 'effect_channel.dart';

/// Место живого эффекта на экране. В свёрнутом приложении эффект стоит и не тратит заряд.
class EffectView extends StatefulWidget {
  const EffectView({
    required this.kind,
    required this.isPlaying,
    required this.onFailed,
    this.onMeasured,
    this.onReady,
    this.isCovered = false,
    this.takesTouches = false,
    this.isDirect = false,
    this.isUnder = false,
    super.key,
  });

  /// Имя эффекта в `EffectKind`.
  final String kind;
  final bool isPlaying;

  /// Закрыт другим экраном: стоит, но остаётся готовым.
  final bool isCovered;

  /// Отзывается на пальцы.
  final bool takesTouches;

  /// Занимает весь экран: кадрам незачем идти через Flutter, так быстрее.
  final bool isDirect;

  /// Лежит под экраном Flutter, а здесь для него оставлено пустое место.
  final bool isUnder;
  final VoidCallback onFailed;
  final ValueChanged<EffectPace>? onMeasured;

  /// Эффект создан: ему можно рассказывать новости.
  final ValueChanged<Effect>? onReady;

  @override
  State<EffectView> createState() => _EffectViewState();
}

class _EffectViewState extends State<EffectView> with WidgetsBindingObserver {
  Effect? _effect;
  Size _size = Size.zero;
  bool _isVisible = true;
  EffectPace? _written;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final now = WidgetsBinding.instance.lifecycleState;
    if (now != null) _isVisible = _shows(now);
    unawaited(_create());
  }

  Future<void> _create() async {
    // Плотность экрана известна только после первого построения.
    await Future<void>.value();
    if (!mounted) return;
    final Effect effect;
    try {
      effect = await Effect.create(
        widget.kind,
        density: MediaQuery.devicePixelRatioOf(context),
        isDirect: widget.isDirect,
        isUnder: widget.isUnder,
      );
    } on PlatformException catch (error) {
      return _fail('$error');
    } on MissingPluginException {
      return _fail('нет на этом устройстве');
    }
    if (!mounted) return effect.dispose();
    effect
      ..onFailed = (() => _fail('видеочип отказался'))
      ..onMeasured = _measured;
    setState(() => _effect = effect);
    if (!_size.isEmpty) effect.resize(_size);
    _show();
    widget.onReady?.call(effect);
  }

  void _fail(String reason) {
    Journal.shared?.add(JournalLevel.error, 'effects', '${widget.kind}: $reason');
    if (mounted) widget.onFailed();
  }

  void _measured(EffectPace pace) {
    widget.onMeasured?.call(pace);
    // В журнал идёт первый замер и каждая заметная перемена.
    final last = _written;
    if (last != null && (pace.rate - last.rate).abs() <= 6 && pace.scale == last.scale) return;
    _written = pace;
    Journal.shared?.add(
      JournalLevel.notice,
      'effects',
      '${widget.kind} ${pace.rate} к/с из ${pace.granted}, чёткость ${pace.scale}',
    );
  }

  void _show() {
    final look = Look.of(context);
    _effect?.show(
      isPlaying: widget.isPlaying,
      isVisible: _isVisible && !widget.isCovered,
      isCalm: MediaQuery.disableAnimationsOf(context),
      theme: look.isMatrix
          ? 'matrix'
          : look.isDark
          ? 'dark'
          : 'light',
    );
  }

  static bool _shows(AppLifecycleState state) =>
      state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _show();
  }

  @override
  void didUpdateWidget(EffectView old) {
    super.didUpdateWidget(old);
    if (old.isPlaying != widget.isPlaying || old.isCovered != widget.isCovered) _show();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isVisible = _shows(state);
    _show();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _effect?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, area) {
      if (area.biggest != _size) {
        _size = area.biggest;
        _effect?.resize(_size);
      }
      final effect = _effect;
      return effect == null || widget.isUnder
          ? const SizedBox.expand()
          : NativeView.effect(effect.texture, takesTouches: widget.takesTouches, isDirect: effect.isDirect);
    },
  );
}
