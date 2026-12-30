import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/services.dart';
import '../look/dialogs.dart';
import '../look/glass.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../torrents/film_shop.dart';
import '../tv/tv_link.dart';
import 'web_address.dart';
import 'web_bars.dart';
import 'web_cast.dart';
import 'web_memory.dart';
import 'web_pane.dart';
import 'web_start.dart';

/// На Mac браузер есть и так.
bool get hasBrowser => const {TargetPlatform.android, TargetPlatform.iOS}.contains(defaultTargetPlatform);

enum _Menu { style, full, forget }

/// Встроенный браузер: любой сайт в цветах приложения, а раздачи с него сразу уходят в плеер.
class WebScreen extends StatefulWidget {
  const WebScreen({this.pane, super.key});

  /// В проверках окно подставное.
  final WebPane? pane;

  @override
  State<WebScreen> createState() => _WebScreenState();
}

class _WebScreenState extends State<WebScreen> {
  late final _services = Scope.of(context);
  late final FilmShop _shop = _services.films!;
  late final _memory = WebMemory(_services.memory);
  late final WebPane _pane = (widget.pane ?? WebPane())
    ..onTorrent = _take
    ..onNote = _services.toasts.show
    ..addListener(_changed);
  late final _cast = WebCast(_services, _pane, _memory);
  String _page = '';
  bool _isStart = true, _isResting = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final look = Look.of(context);
    unawaited(_pane.restyle(_styleFor(look)));
    _rest(isHidden: !TickerMode.valuesOf(context).enabled);
  }

  String _styleFor(Look look) => _memory.asSite
      ? 'site'
      : look.isMatrix
      ? 'matrix'
      : look.isDark
      ? 'dark'
      : 'site';

  /// Сверху плеер, другая вкладка или закладки: страница не должна играть и считать.
  void _rest({bool? isHidden}) {
    final isNeeded = _isStart || (isHidden ?? !TickerMode.valuesOf(context).enabled);
    if (isNeeded == _isResting) return;
    _isResting = isNeeded;
    _cast.mirror.rest(isNeeded: isNeeded);
    _pane.rest(isNeeded: isNeeded);
  }

  void _changed() {
    if (_page != _pane.url) _cast.leave();
    _page = _pane.url;
    if (!_pane.isLoading && _pane.trouble == null && _pane.url.startsWith('http')) {
      _memory.last = (url: _pane.url, title: _pane.title.isEmpty ? WebAddress.site(_pane.url) : _pane.title);
    }
  }

  void _take(Object torrent) =>
      unawaited(torrent is String ? _shop.take(torrent) : _shop.takeTorrent(torrent as List<int>));

  void _open(String typed) {
    if (typed.startsWith('magnet:')) return _take(typed);
    _pane.go(WebAddress.from(typed)!);
    _show(isStart: false);
  }

  /// Та же страница с тем же путём назад, если приложение с тех пор не закрывали.
  void _resume() {
    if (_pane.turn == null) _pane.go(_memory.last!.url, resumes: true);
    _show(isStart: false);
  }

  void _show({required bool isStart}) {
    setState(() => _isStart = isStart);
    _rest();
  }

  void _back() {
    if (_pane.isFull) return _pane.shrink();
    if (!_isStart && _pane.canBack) return _pane.back();
    if (!_isStart) return _show(isStart: true);
    Navigator.of(context).pop();
  }

  Future<void> _menu() async {
    final choice = await askBelow(
      context,
      title: 'Браузер',
      choices: [
        (_memory.asSite ? 'Сайты в цветах AxrTube' : 'Сайты в их собственных цветах', _Menu.style),
        (_memory.fullOnTv ? 'Полный экран оставлять на телефоне' : 'Полный экран отправлять на телевизор', _Menu.full),
        ('Выйти со всех сайтов', _Menu.forget),
      ],
    );
    if (!mounted || choice == null) return;
    if (choice == _Menu.style) {
      _memory.asSite = !_memory.asSite;
      return unawaited(_pane.restyle(_styleFor(Look.of(context))));
    }
    if (choice == _Menu.full) {
      _memory.fullOnTv = !_memory.fullOnTv;
      return;
    }
    final isSure = await askBelow(
      context,
      title: 'Выйти со всех сайтов?',
      note: 'Браузер забудет все входы. Закладки останутся.',
      choices: [('Выйти', true)],
    );
    if (!(isSure ?? false)) return;
    await WebPane.forgetSignIns();
    if (!mounted) return;
    if (!_isStart) _pane.reload();
    _services.toasts.show('Входы на сайты забыты');
  }

  @override
  void dispose() {
    _cast.dispose();
    _pane
      ..removeListener(_changed)
      ..dispose();
    _memory.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Material(
        color: look.background,
        child: Padding(
          // Клавиатура закрывает нижние панели сама.
          padding: EdgeInsets.only(
            top: MediaQuery.paddingOf(context).top,
            bottom: keyboard > 0 ? keyboard : TabBarHeight.of(context),
          ),
          child: ListenableBuilder(
            listenable: Listenable.merge([_pane, _memory, _shop, _cast, _services.tvSigns]),
            builder: (context, _) => Column(
              children: [
                WebAddressBar(
                  pane: _pane,
                  isStart: _isStart,
                  onClose: () => Navigator.of(context).pop(),
                  onGo: _open,
                  onMenu: () => unawaited(_menu()),
                ),
                SizedBox(
                  height: 2,
                  child: !_isStart && _pane.isLoading
                      ? LinearProgressIndicator(
                          value: _pane.progress / 100,
                          color: look.accent,
                          backgroundColor: Colors.transparent,
                        )
                      : null,
                ),
                if (_shop.work case final work?) _Work(work),
                Expanded(child: _body(look)),
                if (keyboard == 0)
                  WebTools(
                    pane: _pane,
                    isStart: _isStart,
                    isMarked: _memory.isMarked(_pane.url),
                    onTv: _cast.canSend ? _cast.press : null,
                    onHome: () => _show(isStart: true),
                    onMark: () =>
                        _memory.isMarked(_pane.url) ? _memory.unmark(_pane.url) : _memory.mark(_pane.url, _pane.title),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(Look look) => Stack(
    children: [
      if (_pane.turn != null)
        Positioned.fill(
          child: Offstage(offstage: _isStart || _pane.trouble != null, child: _pane.window()),
        ),
      if (_isStart)
        Positioned.fill(
          child: WebStart(memory: _memory, onOpen: _open, onResume: _resume),
        )
      else if (_pane.trouble case final trouble?)
        Positioned.fill(child: _Trouble(trouble, onRetry: _pane.reload)),
    ],
  );
}

/// Раздача со страницы уже открывается: поиск раздающих бывает долгим.
class _Work extends StatelessWidget {
  const _Work(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Container(
      height: 40,
      color: look.chip,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        spacing: 12,
        children: [
          SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.5, color: look.accent)),
          Text(text, style: TextStyle(fontSize: 15, color: look.primary)),
        ],
      ),
    );
  }
}

class _Trouble extends StatelessWidget {
  const _Trouble(this.text, {required this.onRetry});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 18,
          children: [
            Icon(Icons.cloud_off, size: 44, color: look.secondary),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, height: 1.35, color: look.primary),
            ),
            Press(
              onTap: onRetry,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(20)),
                child: Text(
                  'Попробовать ещё раз',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: look.primary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
