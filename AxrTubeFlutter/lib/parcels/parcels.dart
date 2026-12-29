import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../journal/journal.dart';
import '../look/toast.dart';
import 'parcel.dart';

/// Передача файлов между своими устройствами. Саму передачу ведёт система, здесь то, что о ней знает экран.
class Parcels extends ChangeNotifier with WidgetsBindingObserver {
  Parcels(this._toasts, this._keyOf, {required this._open, DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const _channel = MethodChannel('axrtube/parcels');
  static const _news = EventChannel('axrtube/parcels/news');
  static const _window = MethodChannel('axrtube/window');
  static const _log = AppLog('Parcels');

  final Toasts _toasts;
  final String? Function() _keyOf;

  /// Показать страницу передачи; `false` — экран ещё не готов.
  final bool Function() _open;
  final DateTime Function() _now;

  StreamSubscription<Object?>? _heard;
  Timer? _again, _bell;
  String? _air;
  bool _isShown = false;

  List<Peer> peers = const [];
  List<Parcel> all = const [];

  /// Имена выбранного: осталось сказать, куда отправить.
  List<String> tray = const [];

  /// Где лежит выбранное, если оно одно.
  String? path;

  /// Какое устройство просится передать впервые.
  String? question;

  /// Почему не видно других.
  String? problem;

  final _marks = <String, List<(DateTime, int)>>{};

  void start(Listenable profile) {
    _heard = _news.receiveBroadcastStream().listen(_hear, onError: (_) {});
    WidgetsBinding.instance.addObserver(this);
    profile.addListener(_keyChanged);
    _keyChanged();
  }

  void _keyChanged() {
    _log.notice('[parcel] ${isSignedIn ? 'слушаю своих' : 'без аккаунта не работает'}');
    _do('start', _keyOf());
  }

  /// Имён файлов в журнале нет.
  void _note(List<Peer> peers, List<Parcel> all, String? problem) {
    if (peers.length != this.peers.length) _log.notice('[parcel] рядом: ${peers.map((one) => one.name).join(', ')}');
    if (problem != null && problem != this.problem) _log.error('[parcel] $problem');
    final before = {for (final one in this.all) one.id: one.stage};
    for (final one in all.where((one) => before[one.id] != one.stage)) {
      _log.notice(
        '[parcel] ${one.isMine ? 'на' : 'с'} ${one.peer}: ${one.stage.name}, '
        '${one.done ~/ 1000000} из ${one.size ~/ 1000000} МБ, файлов ${one.files}'
        '${one.problem == null ? '' : ', ${one.problem}'}',
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _do('wake');
  }

  bool get isSignedIn => _keyOf() != null;

  void _hear(Object? news) {
    if (news is! Map) return;
    List<Map<Object?, Object?>> maps(String name) => [...(news[name] as List? ?? const []).whereType()];
    final near = [for (final one in maps('peers')) (id: '${one['id']}', name: '${one['name']}')];
    final list = [for (final one in maps('parcels')) Parcel.read(one)];
    _note(near, list, news['problem'] as String?);
    if (news['air'] case final String step when step != _air) _log.notice('[parcel] Bluetooth: ${_air = step}');
    _chime(list, isArrived: news['arrived'] != null);
    peers = near;
    all = list;
    final asked = question != null || tray.isNotEmpty;
    tray = [...(news['tray'] as List? ?? const []).whereType()];
    path = news['path'] as String?;
    question = news['question'] as String?;
    problem = news['problem'] as String?;
    question == null ? _hush() : _ring();
    if (news['arrived'] case final String title) _greet(title);
    _measure();
    notifyListeners();
    if (!asked && (question != null || tray.isNotEmpty)) _come();
  }

  /// Файл могли прислать раньше, чем открылся экран.
  void _come([int turn = 0]) {
    _again?.cancel();
    if (_isShown || question == null && tray.isEmpty || turn > 20 || _open()) return;
    _again = Timer(const Duration(milliseconds: 300), () => _come(turn + 1));
  }

  /// Где бы человек ни был в приложении, до принятого одно нажатие.
  void _greet(String title) {
    final got = all.where((one) => !one.isMine && one.stage == ParcelStage.done && one.title == title).firstOrNull;
    _toasts.show(
      'Получено: $title',
      time: const Duration(seconds: 10),
      action: got == null ? null : ('Показать', () => show(got)),
    );
  }

  /// Файлы дошли: и сюда, и отсюда.
  void _chime(List<Parcel> now, {required bool isArrived}) {
    final before = {for (final one in all) one.id: one.stage};
    final isSent = now.any(
      (one) =>
          one.isMine && one.stage == ParcelStage.done && before[one.id] != null && before[one.id] != ParcelStage.done,
    );
    if (isArrived || isSent) _do('chime', 'done');
  }

  /// Просят разрешения: сигнал повторяется, пока не ответят, но не дольше минуты.
  void _ring() {
    if (_bell != null) return;
    _do('chime', 'ask');
    _bell = Timer.periodic(const Duration(seconds: 6), (bell) => bell.tick > 9 ? bell.cancel() : _do('chime', 'ask'));
  }

  void _hush() {
    _bell?.cancel();
    _bell = null;
  }

  void _measure() {
    final now = _now();
    _marks.removeWhere((id, _) => !all.any((one) => one.id == id && one.stage == ParcelStage.moving));
    for (final one in all.where((one) => one.stage == ParcelStage.moving)) {
      final marks = _marks.putIfAbsent(one.id, () => [])..add((now, one.done));
      while (marks.length > 2 && now.difference(marks.first.$1) > const Duration(seconds: 4)) {
        marks.removeAt(0);
      }
    }
  }

  /// Байт в секунду за последние секунды.
  int speedOf(Parcel parcel) {
    final marks = _marks[parcel.id];
    if (marks == null || marks.length < 2) return 0;
    final time = marks.last.$1.difference(marks.first.$1).inMilliseconds;
    return time < 500 ? 0 : ((marks.last.$2 - marks.first.$2) * 1000 ~/ time).clamp(0, 1 << 40);
  }

  /// Пока страница на экране, в окно Mac можно бросать и фильмы: они пойдут на отправку.
  void shown({required bool isOn}) {
    _isShown = isOn;
    unawaited(_window.invokeMethod<void>('takesAll', isOn).catchError((_) {}));
  }

  /// `files`, `folder` или `photos`.
  void pick(String what) => _do('pick', what);
  void clear() => _do('clear');
  void send(Peer peer) => _do('send', peer.id);
  void answer({required bool isWelcome}) => _do('answer', isWelcome);
  void retry(Parcel parcel) => _do('retry', parcel.id);
  void forget(Parcel parcel) => _do('forget', parcel.id);

  /// Папка с уже видимым принятым.
  void show(Parcel parcel) => _do('show', parcel.id);

  /// Сам файл в подходящем приложении.
  void open(Parcel parcel) => _do('open', parcel.id);

  /// Папка, куда ложится всё принятое.
  void openFolder() => _do('folder');

  void _do(String what, [Object? about]) => unawaited(_ask(what, about));

  Future<void> _ask(String what, Object? about) async {
    try {
      await _channel.invokeMethod<void>(what, about);
    } on PlatformException catch (error) {
      _toasts.show(error.message ?? 'Не получилось');
    } on MissingPluginException {
      _log.error('[parcel] система не ответила на $what');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _again?.cancel();
    _hush();
    unawaited(_heard?.cancel());
    super.dispose();
  }
}
