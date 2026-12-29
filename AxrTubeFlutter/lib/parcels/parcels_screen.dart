import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../home/chrome.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../look/touch.dart';
import '../torrents/torrent.dart';
import 'parcel.dart';
import 'parcel_row.dart';
import 'parcels.dart';

/// Передача файлов: что отправить, на какое устройство и как это идёт.
class ParcelsScreen extends StatefulWidget {
  const ParcelsScreen({super.key});

  @override
  State<ParcelsScreen> createState() => _ParcelsScreenState();
}

class _ParcelsScreenState extends State<ParcelsScreen> {
  late final _services = Scope.of(context);
  late final Parcels _parcels = _services.parcels!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _parcels.shown(isOn: true);
  }

  @override
  void dispose() {
    _parcels.shown(isOn: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SubPage(
    title: 'Передача файлов',
    builder: (context, insets) => ListenableBuilder(
      listenable: Listenable.merge([_parcels, _services.profile]),
      builder: (context, _) {
        final look = Look.of(context);
        return ListView(
          padding: insets + const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            if (!_parcels.isSignedIn)
              _note(look, 'Войдите в один и тот же аккаунт на обоих устройствах: по нему они узнают друг друга.')
            else ...[
              if (_parcels.question case final name?) _question(look, name),
              if (_parcels.tray.isEmpty) ..._choice(look) else ..._tray(look),
              if (_parcels.problem case final problem?) _note(look, problem),
            ],
            const SizedBox(height: 20),
            for (final parcel in _parcels.all)
              ParcelRow(
                parcel,
                key: ValueKey(parcel.id),
                speed: _parcels.speedOf(parcel),
                onShow: () => _parcels.show(parcel),
                onOpen: () => _open(parcel),
                onRetry: () => _parcels.retry(parcel),
                onForget: () => _parcels.forget(parcel),
              ),
          ],
        );
      },
    ),
  );

  /// Фильм сразу играет здесь же, остальное открывает система.
  void _open(Parcel parcel) {
    final path = parcel.path;
    if (path != null && _services.films != null && Torrent.isFilm(path)) return unawaited(_services.films!.take(path));
    _parcels.open(parcel);
  }

  List<Widget> _choice(Look look) => [
    Text(
      _services.isDesk ? 'Перетащите сюда файлы или папки' : 'Что отправить?',
      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: look.primary),
    ),
    const SizedBox(height: 6),
    Text(
      _parcels.peers.isEmpty
          ? 'Рядом пока никого. Откройте AxrTube на другом своём устройстве.'
          : 'Рядом: ${_parcels.peers.map((one) => one.name).join(', ')}',
      style: TextStyle(fontSize: 14, color: look.secondary),
    ),
    const SizedBox(height: 14),
    Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        if (!_services.isDesk)
          _button(look, Icons.photo_library_outlined, 'Фото и видео', () => _parcels.pick('photos')),
        _button(
          look,
          Icons.insert_drive_file_outlined,
          _services.isDesk ? 'Выбрать' : 'Файлы',
          () => _parcels.pick('files'),
        ),
        if (!_services.isDesk) _button(look, Icons.folder_outlined, 'Папка', () => _parcels.pick('folder')),
        _button(look, Icons.folder_open, _services.isDesk ? 'Загрузки' : 'Принятое', _parcels.openFolder),
      ],
    ),
  ];

  List<Widget> _tray(Look look) {
    final names = _parcels.tray, path = _parcels.path;
    final canWatch = path != null && !_services.isDesk && _services.films != null && Torrent.isFilm(path);
    return [
      Text(
        'Куда отправить?',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: look.primary),
      ),
      const SizedBox(height: 6),
      Text(
        names.length == 1 ? names.first : '${names.first} и ещё ${names.length - 1}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 14, color: look.secondary),
      ),
      const SizedBox(height: 14),
      if (_parcels.peers.isEmpty)
        _note(look, 'Откройте AxrTube на другом своём устройстве, и оно появится здесь.')
      else
        for (final peer in _parcels.peers) _peer(look, peer),
      const SizedBox(height: 6),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          if (canWatch)
            _button(look, Icons.play_arrow_rounded, 'Смотреть здесь', () {
              _parcels.clear();
              unawaited(_services.films!.take(path));
            }),
          _button(look, Icons.close, 'Отмена', _parcels.clear),
        ],
      ),
    ];
  }

  Widget _peer(Look look, Peer peer) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Press(
      label: 'Отправить на ${peer.name}',
      touch: Touch.act,
      onTap: () => _parcels.send(peer),
      child: Container(
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(16)),
        child: Row(
          spacing: 14,
          children: [
            Icon(_iconOf(peer.name), size: 30, color: look.primary),
            Expanded(
              child: Text(
                peer.name,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: look.primary),
              ),
            ),
            Icon(Icons.arrow_upward_rounded, size: 24, color: look.accent),
          ],
        ),
      ),
    ),
  );

  static IconData _iconOf(String name) => switch (name) {
    'iPhone' => Icons.phone_iphone,
    'MacBook' => Icons.laptop_mac,
    _ when name.contains('Mac') => Icons.desktop_mac_outlined,
    'iPad' => Icons.tablet_mac,
    _ => Icons.phone_android,
  };

  Widget _question(Look look, String name) => Container(
    margin: const EdgeInsets.only(bottom: 20),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(16)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        Text(
          '$name хочет передать файлы. Принимать от него всегда?',
          style: TextStyle(fontSize: 16, color: look.primary),
        ),
        Wrap(
          spacing: 10,
          children: [
            _button(look, Icons.check, 'Принимать', () => _parcels.answer(isWelcome: true), isMain: true),
            _button(look, Icons.close, 'Нет', () => _parcels.answer(isWelcome: false)),
          ],
        ),
      ],
    ),
  );

  Widget _note(Look look, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(text, style: TextStyle(fontSize: 14, color: look.secondary)),
  );

  Widget _button(Look look, IconData icon, String title, VoidCallback job, {bool isMain = false}) {
    final color = isMain ? look.background : look.primary;
    return Press(
      onTap: job,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: isMain ? look.primary : look.chip,
          border: isMain ? null : Border.all(color: look.divider),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Icon(icon, size: 20, color: color),
            Text(
              title,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: color),
            ),
          ],
        ),
      ),
    );
  }
}
