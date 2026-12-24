import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:axrtube/effects/frame_meter.dart';
import 'package:axrtube/effects/sound_terrain.dart';
import 'package:flutter_test/flutter_test.dart';

Duration ms(num value) => Duration(microseconds: (value * 1000).round());

void main() {
  test('считает кадры за последнюю секунду и опоздавшие', () {
    final meter = FrameMeter();
    for (var frame = 0; frame < 240; frame++) {
      meter.record(at: ms(frame * 1000 / 120), work: ms(frame % 10 == 0 ? 12 : 4), refreshRate: 120);
    }
    expect((meter.perSecond, meter.latePerSecond), (120, 12));
  });

  test('чёткость уступает плавности и возвращается не спеша', () {
    final sharpness = EffectSharpness();
    for (var second = 0; second < 30; second++) {
      sharpness.adapt(shown: 100, late: 40, refreshRate: 120);
    }
    expect(sharpness.value, EffectSharpness.lowest);
    for (var second = 0; second < 4; second++) {
      sharpness.adapt(shown: 120, late: 0, refreshRate: 120);
    }
    expect(sharpness.value, EffectSharpness.lowest);
    sharpness.adapt(shown: 120, late: 0, refreshRate: 120);
    expect(sharpness.value, greaterThan(EffectSharpness.lowest));
  });

  testWidgets('звук уходит вдаль строка за строкой, а в тишине рельеф оседает', (tester) async {
    await tester.runAsync(() async {
      final terrain = SoundTerrain()..hear(List.generate(SoundTerrain.bands, (band) => band == 0 ? 1 : 0));
      for (var frame = 0; frame < 60; frame++) {
        terrain.advance(1 / 60);
      }
      final data = (await terrain.image.toByteData())!;
      int level(int band, int row) => data.getUint8((row * SoundTerrain.bands + band) * 4);
      expect(level(0, 0), greaterThan(200));
      expect(level(0, 10), greaterThan(150));
      expect(level(12, 0), 0);
      expect(level(0, 60), 0);
      terrain.silence();
      for (var frame = 0; frame < 120; frame++) {
        terrain.advance(1 / 60);
      }
      expect(terrain.energy, lessThan(0.001));
      terrain.dispose();
    });
  });

  testWidgets('шейдер рисует рельеф, и громкий звук светлее тишины', (tester) async {
    await tester.runAsync(() async {
      final program = await ui.FragmentProgram.fromAsset('shaders/waves.frag');
      Future<double> draw(double loudness, String name) async {
        final terrain = SoundTerrain();
        final random = Random(1);
        for (var frame = 0; frame < 300; frame++) {
          if (frame % 5 == 0) {
            terrain.hear(List.generate(SoundTerrain.bands, (_) => loudness * (0.3 + 0.7 * random.nextDouble())));
          }
          terrain.advance(1 / 60);
        }
        const width = 220, height = 478;
        final shader = program.fragmentShader();
        final values = [width * 1.0, height * 1.0, 5.0, terrain.flown, terrain.energy];
        const palette = [0.004, 0.012, 0.010, 0.02, 0.42, 0.24, 0.80, 1.0, 0.88];
        for (final (index, value) in [...values, ...palette].indexed) {
          shader.setFloat(index, value);
        }
        shader.setImageSampler(0, terrain.image, filterQuality: ui.FilterQuality.low);
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder).drawRect(ui.Rect.fromLTWH(0, 0, width * 1.0, height * 1.0), ui.Paint()..shader = shader);
        final image = await recorder.endRecording().toImage(width, height);
        final pixels = (await image.toByteData())!;
        if (Platform.environment['EFFECT_SHOTS'] case final folder?) {
          final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          File('$folder/$name.png').writeAsBytesSync(png.buffer.asUint8List());
        }
        var sum = 0;
        for (var at = 1; at < pixels.lengthInBytes; at += 4) {
          sum += pixels.getUint8(at);
        }
        return sum / (width * height);
      }

      final quiet = await draw(0, 'quiet'), loud = await draw(0.9, 'loud');
      expect(quiet, greaterThan(1));
      expect(loud, greaterThan(quiet * 1.2));
    });
  });
}
