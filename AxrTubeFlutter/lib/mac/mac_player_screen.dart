import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/services.dart';
import '../cinema/cinema_details.dart';
import '../look/look.dart';
import '../player/playback.dart';
import '../player/player_controls.dart';
import '../player/player_sheet.dart';
import '../player/seek_bar.dart';
import '../player/stage.dart';
import '../player/stage_notes.dart';
import '../player/touch.dart';
import '../transcript/captions_model.dart';
import '../watch/comments_sheet.dart';
import '../watch/description_panel.dart';
import '../watch/end_cards.dart';
import '../watch/share_video.dart';
import '../watch/up_next_panel.dart';
import '../watch/watch_details.dart';
import '../watch/watch_model.dart';
import 'mac_keys.dart';
import 'mac_link.dart';

enum _Side { next, description, comments }

/// Страница ролика в широком окне: слева видео и подробности, справа что дальше. Во весь экран — только видео.
class MacPlayerScreen extends StatefulWidget {
  const MacPlayerScreen({super.key});

  @override
  State<MacPlayerScreen> createState() => _MacPlayerScreenState();
}

class _MacPlayerScreenState extends State<MacPlayerScreen> {
  static const _twice = Duration(milliseconds: 350), _link = MacLink();

  late final Services _services = Scope.of(context);
  late final Playback _playback = _services.playback;
  late final _model = WatchModel(_services);
  late final _captions = CaptionsModel(_playback, _services.transcripts, onProblem: _services.toasts.show);
  late final _endCards = EndCardsModel(_playback, _services.tube);
  final _hands = StageHands();
  late final StreamSubscription<bool> _wide;
  DateTime? _clicked;
  bool _isWide = false;
  _Side _side = _Side.next;
  String? _videoId;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_key);
    _wide = _link.wide.listen((isWide) => setState(() => _isWide = _hands.isFullScreen = isWide));
    WidgetsBinding.instance.addPostFrameCallback((_) => _playback.addListener(_changed));
  }

  void _changed() {
    final id = _playback.current?.id;
    if (!mounted) return;
    if (id == null) return Navigator.of(context).pop();
    if (id == _videoId) return;
    // Описание и комментарии прошлого ролика к новому не относятся.
    setState(() {
      _videoId = id;
      _side = _Side.next;
    });
  }

  void _setWide({required bool isOn}) => unawaited(_link.setWide(isOn: isOn));

  void _leave() {
    if (_side != _Side.next) return _show(_Side.next);
    _isWide ? _setWide(isOn: false) : Navigator.of(context).pop();
  }

  void _show(_Side side) => setState(() => _side = side == _side ? _Side.next : side);

  bool _key(KeyEvent event) {
    // Поверх открыто меню: клавиши его.
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return false;
    switch (MacKeys.read(event)) {
      case MacWish.full:
        _setWide(isOn: !_isWide);
      case MacWish.leave:
        _leave();
      default:
        return false;
    }
    return true;
  }

  /// Щелчок ставит на паузу, двойной раскрывает на весь экран; паузу от первого щелчка второй снимает.
  void _click() {
    unawaited(_playback.toggle());
    final now = DateTime.now(), last = _clicked;
    final isTwice = last != null && now.difference(last) < _twice;
    _clicked = isTwice ? null : now;
    if (isTwice) _setWide(isOn: !_isWide);
  }

  void _moved() => _hands.areControlsVisible ? _hands.touched() : _hands.show();

  StageActions get _actions => StageActions(
    click: _click,
    minimize: () => _isWide ? _setWide(isOn: false) : Navigator.of(context).pop(),
    expand: () => _setWide(isOn: true),
    float: () async {
      if (!await _services.device.float()) _services.toasts.show('В окошко уходят только ролики YouTube');
    },
    captions: () => openCaptions(context, _captions),
    settings: () => openPlayerSettings(context, _captions),
    comments: () => _show(_Side.comments),
    share: () {
      if (_playback.current case final video?) unawaited(shareVideo(_services, video));
    },
    upNext: () => _show(_Side.next),
    rate: (rating) => unawaited(_model.rate(rating)),
    rating: _model.rating,
  );

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_key);
    _playback.removeListener(_changed);
    unawaited(_wide.cancel());
    if (_isWide) _setWide(isOn: false);
    _model.dispose();
    _captions.dispose();
    _endCards.dispose();
    _hands.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    color: _isWide ? Colors.black : Look.of(context).background,
    child: ListenableBuilder(
      listenable: Listenable.merge([_model, _services.settings]),
      builder: (context, _) => _isWide ? _full() : _page(),
    ),
  );

  Widget _stage() => ListenableBuilder(
    listenable: _hands,
    builder: (_, child) => MouseRegion(
      cursor: _hands.areControlsVisible ? SystemMouseCursors.basic : SystemMouseCursors.none,
      onHover: (_) => _moved(),
      onExit: (_) => _hands.hide(),
      child: child,
    ),
    child: Stage(
      pulse: _services.pulse,
      playback: _playback,
      hands: _hands,
      actions: _actions,
      captions: _captions,
      endCards: _endCards,
      stats: _services.stats,
      isCovered: false,
      onDrag: (_) {},
    ),
  );

  Widget _full() => Row(
    children: [
      Expanded(child: _stage()),
      if (_side != _Side.next) SizedBox(width: 420, child: _sidePanel()),
    ],
  );

  Widget _page() => LayoutBuilder(
    builder: (context, place) {
      final hasSide = !_playback.isFilm || _side != _Side.next;
      final side = hasSide ? (place.maxWidth * 0.3).clamp(300.0, 420.0) : 0.0, width = place.maxWidth - side;
      // Сверху полоса, за которую таскают окно; снизу должно остаться место названию.
      const top = 30.0;
      final height = min(width * 9 / 16, place.maxHeight - top - 190).clamp(200.0, double.infinity).roundToDouble();
      return Padding(
        padding: const EdgeInsets.only(top: top),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _main(height)),
            if (hasSide) SizedBox(width: side, child: _sidePanel()),
          ],
        ),
      );
    },
  );

  Widget _main(double height) => Stack(
    children: [
      Positioned.fill(
        top: height,
        child: _playback.isFilm
            ? CinemaDetails(playback: _playback, pulse: _services.pulse, films: _services.films)
            : WatchDetails(
                model: _model,
                onDescription: () => _show(_Side.description),
                onComments: () => _show(_Side.comments),
                onSpoken: () {},
                showsRelated: false,
              ),
      ),
      Positioned(left: 0, right: 0, top: 0, height: height, child: _stage()),
      Positioned(
        left: 0,
        right: 0,
        top: height - SeekBar.above,
        child: SeekBar(playback: _playback, hands: _hands, track: seekTrack(context, isCombat: false)),
      ),
    ],
  );

  Widget _sidePanel() => switch (_side) {
    _Side.next => const UpNextPanel(),
    _Side.description => DescriptionPanel(model: _model, onClose: () => _show(_Side.next)),
    _Side.comments => CommentsPanel(videoId: _playback.current?.id ?? '', onClose: () => _show(_Side.next)),
  };
}
