import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'frame_meter.dart';
import 'sound_terrain.dart';

/// «Волны 3D» под звук. На паузе оседает и замирает, свёрнутое приложение не тратит ничего.
class WavesView extends StatefulWidget {
  const WavesView({required this.sound, required this.isPlaying, this.onFrames, super.key});

  final Stream<List<double>> sound;
  final bool isPlaying;

  /// Раз в секунду: кадров, опоздавших, частота экрана, чёткость.
  final void Function(int shown, int late, double refreshRate, double sharpness)? onFrames;

  @override
  State<WavesView> createState() => _WavesViewState();
}

class _WavesViewState extends State<WavesView> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// После паузы рельеф успевает осесть, потом рисовать незачем.
  static const _settling = Duration(seconds: 2);

  final _terrain = SoundTerrain();
  final _meter = FrameMeter();
  final _sharpness = EffectSharpness();
  final _frame = ValueNotifier(0);
  late final Ticker _ticker;
  StreamSubscription<List<double>>? _hearing;
  Timer? _settle;
  Timer? _second;
  ui.FragmentShader? _shader;
  Duration _last = Duration.zero;
  double _time = 0;
  bool _isVisible = true;

  double _refreshRate = 120;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    WidgetsBinding.instance.addObserver(this);
    SchedulerBinding.instance.addTimingsCallback(_measure);
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _refreshRate = View.of(context).display.refreshRate;
  }

  Future<void> _load() async {
    final program = await ui.FragmentProgram.fromAsset('shaders/waves.frag');
    if (!mounted) return;
    setState(() => _shader = program.fragmentShader());
    _update();
  }

  @override
  void didUpdateWidget(WavesView old) {
    super.didUpdateWidget(old);
    if (old.isPlaying != widget.isPlaying) _update();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isVisible = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    _update();
  }

  void _update() {
    _settle?.cancel();
    if (_isVisible && widget.isPlaying && _shader != null) {
      _hearing ??= widget.sound.listen(_terrain.hear);
      if (!_ticker.isActive) {
        _last = Duration.zero;
        unawaited(_ticker.start());
      }
      _second ??= Timer.periodic(const Duration(seconds: 1), (_) => _report());
      return;
    }
    unawaited(_hearing?.cancel());
    _hearing = null;
    _terrain.silence();
    if (_isVisible) {
      _settle = Timer(_settling, _rest);
    } else {
      _rest();
    }
  }

  void _rest() {
    _ticker.stop();
    _second?.cancel();
    _second = null;
  }

  void _tick(Duration elapsed) {
    // После задержки не прыгаем, а продолжаем с того же места.
    final step = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = elapsed;
    _time += step;
    _terrain.advance(step);
    _frame.value++;
  }

  void _measure(List<FrameTiming> frames) {
    for (final frame in frames) {
      _meter.add(frame, refreshRate: _refreshRate);
    }
  }

  void _report() {
    final shown = _meter.perSecond, late = _meter.latePerSecond, rate = _refreshRate;
    _sharpness.adapt(shown: shown, late: late, refreshRate: rate);
    widget.onFrames?.call(shown, late, rate, _sharpness.value);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SchedulerBinding.instance.removeTimingsCallback(_measure);
    _settle?.cancel();
    _second?.cancel();
    unawaited(_hearing?.cancel());
    _ticker.dispose();
    _frame.dispose();
    _terrain.dispose();
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shader = _shader;
    if (shader == null) return const SizedBox.expand();
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _WavesPainter(
          shader,
          _terrain,
          _sharpness,
          () => _time,
          MediaQuery.devicePixelRatioOf(context),
          repaint: _frame,
        ),
      ),
    );
  }
}

class _WavesPainter extends CustomPainter {
  _WavesPainter(this.shader, this.terrain, this.sharpness, this.time, this.pixelRatio, {super.repaint});

  final ui.FragmentShader shader;
  final SoundTerrain terrain;
  final EffectSharpness sharpness;
  final double Function() time;
  final double pixelRatio;

  static const _palette = [0.004, 0.012, 0.010, 0.02, 0.42, 0.24, 0.80, 1.0, 0.88];

  @override
  void paint(Canvas canvas, Size size) {
    // Считаем на уменьшенном холсте и растягиваем: полная чёткость на 120 Гц телефону не по силам.
    final scale = pixelRatio * sharpness.value;
    final width = (size.width * scale).ceil(), height = (size.height * scale).ceil();
    if (width < 1 || height < 1) return;
    final values = [width * 1.0, height * 1.0, time(), terrain.flown, terrain.energy, ..._palette];
    for (final (index, value) in values.indexed) {
      shader.setFloat(index, value);
    }
    shader.setImageSampler(0, terrain.image, filterQuality: FilterQuality.low);

    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(Rect.fromLTWH(0, 0, width * 1.0, height * 1.0), Paint()..shader = shader);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(width, height);
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, width * 1.0, height * 1.0),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
    image.dispose();
    picture.dispose();
  }

  @override
  bool shouldRepaint(_WavesPainter old) => old.shader != shader || old.pixelRatio != pixelRatio;
}
