import 'dart:async';

import 'package:flutter/foundation.dart';

import '../app/services.dart';
import '../channel/channel.dart';
import '../channel/followed.dart';
import '../cinema/cinema_file.dart';
import '../feed/video.dart';

/// Канал, оценка и сохранение играющего ролика.
class WatchModel extends ChangeNotifier {
  WatchModel(this._services) {
    for (final source in _sources) {
      source.addListener(_changed);
    }
    _services.library.ticks.addListener(_ticked);
    // Модель создаётся посреди построения экрана, а запрос тут же будит другие экраны.
    scheduleMicrotask(_changed);
  }

  final Services _services;
  bool _isClosed = false;

  List<Listenable> get _sources => [
    _services.opinions,
    _services.playback,
    _services.followed,
    _services.library,
    _services.settings,
    _services.account,
  ];

  /// Проценты на кнопке «Сохранить»; остальному до них дела нет.
  void _ticked() {
    if (!_isClosed && (saved ?? 1) < 1) notifyListeners();
  }

  void _changed() {
    if (_isClosed) return;
    final id = isCinema(video?.id) ? null : video?.id, isSignedIn = _services.account.isSignedIn;
    // В боевом режиме сеть тратится только на звук: там видна оценка, которую приложение уже знает.
    if (id != null && !_services.settings.combatMode) unawaited(_services.opinions.ask(id));
    _services.followed.meet(video?.channelId, _isOneAuthor ? _services.playback.page?.channelId : null);
    // Подписки гостя лежат на телефоне, сети они не просят.
    if (!isSignedIn) {
      if (!_services.followed.isLoaded && !_services.followed.isLoading && _services.followed.problem == null) {
        unawaited(_services.followed.open());
      }
    } else if (id != null && channelId != null) {
      unawaited(_services.followed.ask(id));
    }
    notifyListeners();
  }

  /// У совместного ролика карточка и плеер могут назвать разных авторов.
  bool get _isOneAuthor => _services.playback.page?.channel == video?.channel;

  Video? get video => _services.playback.current;
  String? get channelId => switch (_services.playback.page?.channelId ?? video?.channelId) {
    final id? when id.isNotEmpty => id,
    _ => null,
  };
  String get channel => _services.playback.page?.channel ?? video?.channel ?? '';
  Rating get rating => _services.opinions.of(video?.id ?? '') ?? Rating.none;

  /// `null`, пока подписка неизвестна.
  bool? get isSubscribed => channelId == null ? null : _services.followed.contains(channelId!);

  Future<void> rate(Rating pressed) async {
    final id = video?.id;
    if (id == null || isCinema(id)) return;
    if (!_services.account.isSignedIn) return _services.toasts.show('Войдите, чтобы оценить видео');
    if (await _services.opinions.press(id, pressed) == false) _services.toasts.show('Не удалось поставить оценку');
  }

  Future<void> toggleSubscription() async {
    final id = channelId;
    if (id == null) return;
    try {
      final isOn = await _services.followed.toggle(
        Channel(id: id, title: channel, picture: _services.playback.page?.picture),
      );
      if (isOn != null) _services.toasts.show(isOn ? 'Подписка оформлена' : 'Подписка отменена');
    } on Refused {
      _services.toasts.show('Не удалось изменить подписку');
    }
  }

  /// Доля сохранённого; `null`, если человек ролик не сохранял.
  double? get saved => switch (video?.id) {
    final id? when _services.library.isWanted(id) => _services.library.progress(id),
    _ => null,
  };

  @override
  void dispose() {
    _isClosed = true;
    _services.library.ticks.removeListener(_ticked);
    for (final source in _sources) {
      source.removeListener(_changed);
    }
    super.dispose();
  }
}
