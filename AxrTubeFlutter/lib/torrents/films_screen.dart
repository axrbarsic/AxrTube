import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../cinema/open_film.dart';
import '../home/chrome.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../settings/rows.dart';
import '../web/web_screen.dart';
import 'film_shop.dart';
import 'sample.dart';
import 'series_screen.dart';
import 'torrent_list.dart';
import 'vpn_row.dart';

/// Фильмы и торренты на телефоне: страница поверх вкладки.
class FilmsScreen extends StatelessWidget {
  const FilmsScreen({super.key});

  @override
  Widget build(BuildContext context) => SubPage(
    title: 'Фильмы и торренты',
    builder: (_, insets) => FilmsPage(insets: insets),
  );
}

/// Куда вставить ссылку, выбор файла и всё, что качается. Нажали на фильм — он пошёл, докачан или нет.
class FilmsPage extends StatefulWidget {
  const FilmsPage({required this.insets, super.key});

  final EdgeInsets insets;

  @override
  State<FilmsPage> createState() => _FilmsPageState();
}

class _FilmsPageState extends State<FilmsPage> {
  late final _services = Scope.of(context);
  late final FilmShop _shop = _services.films!;
  final _text = TextEditingController(), _place = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _place.dispose();
    super.dispose();
  }

  void _send() {
    final text = _text.text.trim();
    if (text.isEmpty) {
      _place.requestFocus();
      return _services.toasts.show('Вставьте ссылку magnet');
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _text.clear();
    unawaited(_shop.take(text));
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([_shop, _shop.torrents]),
      builder: (context, _) => ListView(
        padding: widget.insets + const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Text(
            _services.isDesk ? 'Перетащите в окно фильм или файл .torrent' : 'Фильм из файла или торрента',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: look.primary),
          ),
          const SizedBox(height: 6),
          Text(
            'Торрент можно смотреть сразу и перематывать: нужные куски докачаются первыми.',
            style: TextStyle(fontSize: 14, color: look.secondary),
          ),
          const SizedBox(height: 16),
          if (_shop.work case final work?)
            SizedBox(
              height: 48,
              child: Row(
                spacing: 14,
                children: [
                  const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
                  Text(work, style: TextStyle(fontSize: 16, color: look.primary)),
                ],
              ),
            )
          else ...[
            Container(
              height: 48,
              padding: const EdgeInsets.only(left: 16, right: 4),
              decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(16)),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _text,
                      focusNode: _place,
                      autocorrect: false,
                      onSubmitted: (_) => _send(),
                      style: TextStyle(fontSize: 16, color: look.primary),
                      decoration: InputDecoration(
                        hintText: 'Ссылка magnet',
                        hintStyle: TextStyle(color: look.secondary),
                        border: InputBorder.none,
                        // Поле отзывается на касание во всю высоту строки.
                        contentPadding: const EdgeInsets.symmetric(vertical: 12),
                        isDense: true,
                      ),
                    ),
                  ),
                  IconPress(Icons.play_arrow_rounded, label: 'Смотреть', color: look.primary, size: 28, onTap: _send),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (hasBrowser)
                  _button(look, Icons.language, 'Браузер', () async => _services.pages.open(const WebScreen())),
                _button(look, Icons.folder_open, 'Выбрать файл', _services.openFilm),
                if (_shop.torrents.all.every((torrent) => torrent.id != Sample.id))
                  _button(look, Icons.movie_outlined, 'Пробный сериал ${Sample.name}', _shop.takeSample),
              ],
            ),
          ],
          const SizedBox(height: 10),
          const VpnRow(),
          if (hasBrowser) ...[
            ListenableBuilder(
              listenable: _services.settings,
              builder: (_, _) => SwitchRow(
                title: 'Качать через мобильный интернет',
                note: 'Фильм может занять несколько гигабайт',
                value: _services.settings.torrentsOnCellular,
                onChanged: (isOn) => _services.settings.torrentsOnCellular = isOn,
              ),
            ),
          ],
          const SizedBox(height: 24),
          TorrentList(
            shop: _shop,
            toasts: _services.toasts,
            onOpen: (torrent) => _services.pages.open(SeriesScreen(torrent: torrent)),
          ),
        ],
      ),
    );
  }

  Widget _button(Look look, IconData icon, String title, Future<void> Function() job) => Press(
    onTap: () => unawaited(job()),
    child: Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Icon(icon, size: 20, color: look.primary),
          Text(
            title,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: look.primary),
          ),
        ],
      ),
    ),
  );
}
