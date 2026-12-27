import 'dart:async';

import 'package:flutter/foundation.dart';

import '../app/services.dart';
import '../channel/channel.dart';
import '../channel/relation_model.dart';
import '../cinema/cinema_file.dart';
import '../feed/video.dart';

/// Канал, оценка и сохранение играющего ролика.
class WatchModel extends ChangeNotifier {
  WatchModel(this._services) : _relation = RelationModel(_services.channels) {
    for (final source in _sources) {
      source.addListener(_changed);
    }
    _services.library.ticks.addListener(_ticked);
    // Модель создаётся посреди построения экрана, а запрос тут же будит другие экраны.
    scheduleMicrotask(_changed);
  }

  final Services _services;
  final RelationModel _relation;
  bool _isBusy = false, _isClosed = false;

  List<Listenable> get _sources => [
    _relation,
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
    // В боевом режиме сеть тратится только на звук: об оценке спросим, когда её поставят.
    final isCombat = _services.settings.combatMode, isSignedIn = _services.account.isSignedIn;
    if (!isCombat) unawaited(_relation.show(isSignedIn && !isCinema(video?.id) ? video?.id : null));
    // Подписки гостя лежат на телефоне, сети они не просят.
    if (!isSignedIn) {
      if (!_services.followed.isLoaded && !_services.followed.isLoading && _services.followed.problem == null) {
        unawaited(_services.followed.open());
      }
    } else if (channelId case final channel? when video != null) {
      unawaited(_services.followed.ask(channel, video!.id));
    }
    notifyListeners();
  }

  Video? get video => _services.playback.current;
  String? get channelId => switch (_services.playback.page?.channelId ?? video?.channelId) {
    final id? when id.isNotEmpty => id,
    _ => null,
  };
  String get channel => _services.playback.page?.channel ?? video?.channel ?? '';
  Rating get rating => _relation.relation?.rating ?? Rating.none;

  /// `null`, пока подписка неизвестна.
  bool? get isSubscribed => channelId == null ? null : _services.followed.contains(channelId!);

  Future<void> rate(Rating pressed) async {
    final id = video?.id;
    if (id == null || isCinema(id)) return;
    if (!_services.account.isSignedIn) return _services.toasts.show('Войдите, чтобы оценить видео');
    await _relation.show(id);
    await _relation.rate(pressed);
    if (!_isClosed && (_relation.relation == null || _relation.problem != null)) {
      _services.toasts.show('Не удалось поставить оценку');
    }
  }

  Future<void> toggleSubscription() async {
    final id = channelId;
    if (id == null || _isBusy) return;
    _isBusy = true;
    final followed = _services.followed, picture = _services.playback.page?.picture;
    try {
      if (followed.contains(id) == null) await (video == null ? followed.refresh() : followed.ask(id, video!.id));
      final isOn = followed.contains(id);
      if (isOn == null) {
        _services.toasts.show('Не удалось узнать о подписке');
      } else {
        await followed.setFollowed(
          Channel(id: id, title: channel, picture: picture),
          isOn: !isOn,
        );
        _services.toasts.show(isOn ? 'Подписка отменена' : 'Подписка оформлена');
      }
    } on Exception {
      _services.toasts.show('Не удалось изменить подписку');
    }
    _isBusy = false;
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
    _relation.dispose();
    super.dispose();
  }
}
