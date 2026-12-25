import 'package:axrtube/effects/beam_view.dart';
import 'package:axrtube/effects/effect_view.dart';
import 'package:axrtube/effects/scope_style.dart';
import 'package:axrtube/look/look.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel('axrtube/effects');

void main() {
  final calls = <MethodCall>[];

  void answer(WidgetTester tester, {bool works = true}) {
    calls.clear();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      if (call.method != 'create') return null;
      return works ? 7 : throw PlatformException(code: 'gl');
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null));
  }

  Future<void> news(WidgetTester tester, String method, Map<String, Object> values) async {
    final message = const StandardMethodCodec().encodeMethodCall(MethodCall(method, {'id': 7, ...values}));
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(_channel.name, message, (_) {});
  }

  Widget page(Widget child) => MaterialApp(
    theme: ThemeData(extensions: const [Look.dark]),
    home: Center(child: SizedBox(width: 300, height: 200, child: child)),
  );

  Map<Object?, Object?> last(String method) =>
      calls.lastWhere((call) => call.method == method).arguments as Map<Object?, Object?>;

  testWidgets('эффект знает размер, тему, звучит ли ролик, и уходит вместе с экраном', (tester) async {
    answer(tester);
    var pace = 0, failures = 0;
    Widget view({required bool isPlaying}) => page(
      EffectView(
        kind: 'fog',
        isPlaying: isPlaying,
        onFailed: () => failures++,
        onMeasured: (measured) => pace = measured.rate,
      ),
    );
    await tester.pumpWidget(view(isPlaying: true));
    await tester.pumpAndSettle();
    expect(tester.widget<Texture>(find.byType(Texture)).textureId, 7);
    expect((last('resize')['width'], last('resize')['height']), (300.0, 200.0));
    expect((last('show')['theme'], last('show')['isPlaying']), ('dark', true));
    await tester.pumpWidget(view(isPlaying: false));
    expect(last('show')['isPlaying'], false);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    expect(last('show')['isVisible'], false);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(last('show')['isVisible'], true);

    await news(tester, 'measured', {'rate': 118, 'granted': 120, 'scale': 2.0});
    await news(tester, 'failed', {});
    expect((pace, failures), (118, 1));
    await tester.pumpWidget(page(const SizedBox()));
    expect(calls.last.method, 'dispose');
  });

  testWidgets('без видеочипа эффект сразу просит запасной вид', (tester) async {
    answer(tester, works: false);
    var failures = 0;
    await tester.pumpWidget(page(EffectView(kind: 'fog', isPlaying: true, onFailed: () => failures++)));
    await tester.pumpAndSettle();
    expect(failures, 1);
  });

  testWidgets('луч слушает звук, только пока ролик играет', (tester) async {
    var listeners = 0;
    final sound = Stream<List<double>>.multi((sink) {
      listeners++;
      sink
        ..add(List.filled(BeamView.bars + 128, 0.5))
        ..onCancel = () => listeners--;
    });
    await tester.pumpWidget(page(BeamView(sound: sound, isPlaying: true)));
    await tester.pump();
    expect(listeners, 1);
    expect(find.byType(BeamView), paints..path());
    await tester.pumpWidget(page(BeamView(sound: sound, isPlaying: false)));
    expect(listeners, 0);
  });

  test('виды осциллографа идут по кругу', () {
    var style = ScopeStyle.fog;
    final titles = [for (final _ in ScopeStyle.values) (style = style.next).title];
    expect(titles, ['Волны 3D', 'Рой', 'Импульс', 'Луч', 'Туман']);
  });
}
