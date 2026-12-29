import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/services.dart';
import '../cinema/cinema_details.dart';
import '../cinema/cinema_file.dart';
import '../cinema/web_film.dart';
import '../look/look.dart';
import '../transcript/captions_model.dart';
import '../transcript/spoken_view.dart';
import '../watch/comments_sheet.dart';
import '../watch/description_panel.dart';
import '../watch/end_cards.dart';
import '../watch/share_video.dart';
import '../watch/up_next_panel.dart';
import '../watch/watch_details.dart';
import '../watch/watch_model.dart';
import 'combat_deck.dart';
import 'playback.dart';
import 'player_controls.dart';
import 'player_sheet.dart';
import 'seek_bar.dart';
import 'stage.dart';
import 'stage_notes.dart';
import 'touch.dart';

/// Что открыто поверх страницы ролика. Одновременно открыто только одно.
enum _Panel { description, comments, upNext, spoken }

/// Страница ролика. Телефон вертикально: видео сверху, подробности снизу. Горизонтально: только видео.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  static const _slideTime = Duration(milliseconds: 220);
  static const _upright = [DeviceOrientation.portraitUp];
  static const _wide = [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight];

  late final Services _services = Scope.of(context);
  late final Playback _playback = _services.playback;
  late final _model = WatchModel(_services);
  late final _captions = CaptionsModel(_playback, _services.transcripts, onProblem: _services.toasts.show);
  late final _endCards = EndCardsModel(_playback, _services.tube);
  final _hands = StageHands();
  _Panel? _panel;
  String? _videoId;

  /// Столько нужно под боевым экраном, чтобы стенограмма поместилась без сжатия.
  static const _roomBelow = 520.0;

  /// Стенограмма уже закрыла страницу целиком: рисовать под ней незачем.
  bool _isPageHidden = false;
  Timer? _hiding;

  /// Страница тянется за пальцем вниз, к свёрнутому ролику.
  final _drag = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    unawaited(SystemChrome.setPreferredOrientations([..._upright, ..._wide]));
    WidgetsBinding.instance.addPostFrameCallback((_) => _playback.addListener(_changed));
  }

  /// Описание и комментарии прошлого ролика к новому не относятся.
  void _changed() {
    final id = _playback.current?.id;
    if (id == null && mounted) return Navigator.of(context).pop();
    if (id == _videoId) return;
    _videoId = id;
    if (_panel != null && _panel != _Panel.spoken) setState(() => _panel = null);
  }

  void _show(_Panel? panel) {
    _hands.hide();
    _hiding?.cancel();
    if (panel == _Panel.spoken) _hiding = Timer(_slideTime * 1.5, () => setState(() => _isPageHidden = true));
    setState(() {
      _panel = panel;
      _isPageHidden = false;
    });
  }

  void _setFullScreen(bool isOn) {
    _drag.value = 0;
    unawaited(SystemChrome.setPreferredOrientations(isOn ? _wide : _upright));
  }

  /// Из полного экрана — на страницу, со страницы — в свёрнутый ролик.
  void _minimize() {
    _drag.value = 0;
    if (_hands.isFullScreen) return _setFullScreen(false);
    Navigator.of(context).pop();
  }

  void _back() {
    if (_panel != null) return _show(null);
    _minimize();
  }

  StageActions get _actions => StageActions(
    minimize: _minimize,
    expand: () => _hands.isFullScreen ? null : _setFullScreen(true),
    float: () async {
      if (!await _services.device.float()) _services.toasts.show('Сначала включите видео');
    },
    captions: () => openCaptions(context, _captions),
    settings: () => openPlayerSettings(context, _captions),
    comments: () => _show(_Panel.comments),
    share: () {
      if (_playback.current case final video?) unawaited(shareVideo(_services, video));
    },
    upNext: () => _show(_Panel.upNext),
    rate: (rating) => unawaited(_model.rate(rating)),
    rating: _model.rating,
  );

  @override
  void dispose() {
    _hiding?.cancel();
    _playback.removeListener(_changed);
    unawaited(SystemChrome.setPreferredOrientations(_upright));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    _model.dispose();
    _captions.dispose();
    _endCards.dispose();
    _hands.dispose();
    _drag.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context), isWide = size.width > size.height;
    if (isWide != _hands.isFullScreen) {
      _hands.isFullScreen = isWide;
      final mode = isWide ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge;
      unawaited(SystemChrome.setEnabledSystemUIMode(mode));
    }
    return PopScope(
      canPop: _panel == null && !isWide,
      onPopInvokedWithResult: (didPop, _) => didPop ? null : _back(),
      child: ListenableBuilder(
        listenable: Listenable.merge([_model, _services.settings]),
        builder: (context, _) {
          final isCombat = _services.settings.combatMode, look = Look.of(context);
          return AnnotatedRegion(
            value: isCombat && !look.isDark ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
            child: Material(
              color: isCombat ? look.background : Colors.black,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Offstage(
                    offstage: _isPageHidden && isCombat && !isWide,
                    child: ValueListenableBuilder(
                      valueListenable: _drag,
                      builder: (_, drag, child) => Transform.translate(
                        offset: Offset(0, drag),
                        child: Transform.scale(
                          scale: 1 - (drag / 1600).clamp(0, 0.15),
                          alignment: Alignment.topCenter,
                          child: Opacity(opacity: 1 - (drag / 900).clamp(0, 0.35), child: child),
                        ),
                      ),
                      child: isWide ? _stage() : SafeArea(bottom: false, child: _page(size.width, isCombat: isCombat)),
                    ),
                  ),
                  if (isWide) _side(),
                  _slide(
                    isShown: _panel == _Panel.spoken && isCombat && _services.settings.spokenTranscript,
                    child: () => ColoredBox(
                      color: look.background,
                      child: SafeArea(child: SpokenView(isStage: true, onToggle: () => _show(null))),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _stage() => Stage(
    pulse: _services.pulse,
    playback: _playback,
    hands: _hands,
    actions: _actions,
    captions: _captions,
    endCards: _endCards,
    stats: _services.stats,
    isCovered: _panel == _Panel.spoken,
    onDrag: (distance) => _drag.value = _hands.isFullScreen ? 0 : distance,
  );

  Widget _page(double width, {required bool isCombat}) {
    final full = (width * (isCombat ? CombatDeck.portraitRatio : 9 / 16)).roundToDouble();
    final screen = MediaQuery.of(context), usable = screen.size.height - screen.viewPadding.vertical;
    final isTight = isCombat && _services.settings.spokenTranscript && usable - full < _roomBelow;
    final height = isTight ? min(full, CombatDeck.tightHeight) : full;
    return Stack(
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: height,
          bottom: 0,
          child: ColoredBox(
            color: Look.of(context).background,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (isCinema(_playback.current?.id))
                  CinemaDetails(
                    playback: _playback,
                    pulse: _services.pulse,
                    films: _services.films,
                    takesItself: _services.tvTakes(_playback.current!.id) || isWebFilm(_playback.current!.id),
                  )
                else
                  WatchDetails(
                    model: _model,
                    onDescription: () => _show(_Panel.description),
                    onComments: () => _show(_Panel.comments),
                    onSpoken: () => _show(_Panel.spoken),
                    isCovered: _panel == _Panel.spoken,
                    isTight: isTight,
                  ),
                _slide(isShown: _panel == _Panel.description, child: _description),
                _slide(isShown: _panel == _Panel.comments, child: _comments),
              ],
            ),
          ),
        ),
        Positioned(left: 0, right: 0, top: 0, height: height, child: _stage()),
        ListenableBuilder(
          listenable: Listenable.merge([_hands, _playback]),
          builder: (_, _) =>
              !isCombat && (_playback.isSoundOnly || _playback.isSoundInstead) && !_hands.areControlsVisible
              ? Positioned(
                  left: 0,
                  right: 0,
                  top: height - SeekBar.above - 32,
                  child: Center(
                    child: _playback.isSoundInstead
                        ? PicturePill(text: 'Видео не открылось · Повторить', onTap: () => unawaited(_playback.retry()))
                        : PicturePill(onTap: () => unawaited(_playback.setPicture(isOn: true))),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        // Зона касания полосы заходит на подробности под видео.
        Positioned(
          left: 0,
          right: 0,
          top: height - SeekBar.above,
          child: SeekBar(
            playback: _playback,
            hands: _hands,
            track: seekTrack(context, isCombat: isCombat),
          ),
        ),
      ],
    );
  }

  Widget _description() => DescriptionPanel(model: _model, onClose: () => _show(null));
  Widget _comments() => CommentsPanel(videoId: _playback.current?.id ?? '', onClose: () => _show(null));

  /// В полном экране панели выезжают справа.
  Widget _side() => Align(
    alignment: Alignment.centerRight,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: _slide(
        isShown: _panel != null && _panel != _Panel.spoken,
        from: const Offset(1, 0),
        child: () => switch (_panel) {
          _Panel.description => _description(),
          _Panel.comments => _comments(),
          _ => UpNextPanel(onClose: () => _show(null)),
        },
      ),
    ),
  );

  Widget _slide({required bool isShown, required Widget Function() child, Offset from = const Offset(0, 1)}) =>
      AnimatedSwitcher(
        duration: _slideTime,
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        layoutBuilder: (now, before) => Stack(fit: StackFit.expand, children: [...before, ?now]),
        transitionBuilder: (panel, time) => SlideTransition(
          position: Tween(begin: from, end: Offset.zero).animate(time),
          child: panel,
        ),
        child: isShown ? KeyedSubtree(key: ValueKey(_panel), child: child()) : const IgnorePointer(),
      );
}
