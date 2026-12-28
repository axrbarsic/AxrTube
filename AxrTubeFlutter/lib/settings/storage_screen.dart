import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../downloads/clear_downloads.dart';
import '../feed/wording.dart';
import '../home/chrome.dart';
import '../journal/journal.dart';
import '../look/dialogs.dart';
import '../storage/room_card.dart';
import '../storage/room_use.dart';
import 'rows.dart';
import 'settings.dart';

/// Строка настроек «Хранилище»: скачанное вместе с запасом просмотра.
class StorageRow extends StatefulWidget {
  const StorageRow({super.key});

  @override
  State<StorageRow> createState() => _StorageRowState();
}

class _StorageRowState extends State<StorageRow> {
  int _streams = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    unawaited(_measure());
  }

  Future<void> _measure() async {
    try {
      final size = await Scope.of(context).streams.size();
      if (mounted) setState(() => _streams = size);
    } on Exception catch (error) {
      const AppLog('Streams').notice('Кэш не измерен: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context);
    return ListenableBuilder(
      listenable: services.library,
      builder: (context, _) => LinkRow(
        title: 'Хранилище',
        value: Wording.bytes(services.library.size + _streams),
        onTap: () async {
          await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const StorageScreen()));
          if (mounted) await _measure();
        },
      ),
    );
  }
}

/// «Хранилище»: всё, что приложение держит на телефоне.
class StorageScreen extends StatefulWidget {
  const StorageScreen({super.key});

  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<StorageScreen> {
  late final Services _services = Scope.of(context);
  late int _pictures = _services.pictures.size;
  int _streams = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_measure()));
  }

  Future<void> _measure() async {
    try {
      final size = await _services.streams.size();
      if (mounted) setState(() => _streams = size);
    } on Exception catch (error) {
      const AppLog('Streams').notice('Кэш не измерен: $error');
    }
  }

  Future<void> _dropStreams() async {
    final isSure = await askBelow<bool>(context, title: 'Очистить кэш просмотра?', choices: [('Очистить', true)]);
    if (!(isSure ?? false)) return;
    await _services.streams.clear();
    await _measure();
  }

  void _setLimit(int megabytes) {
    setState(() => _services.settings.streamLimit = megabytes);
    unawaited(_services.streams.setLimit(megabytes).then((_) => _measure()));
  }

  Future<void> _dropPictures() async {
    await _services.pictures.clear();
    if (mounted) setState(() => _pictures = _services.pictures.size);
  }

  @override
  Widget build(BuildContext context) {
    final library = _services.library;
    return SubPage(
      title: 'Хранилище',
      builder: (context, insets) => ListenableBuilder(
        listenable: library,
        builder: (context, _) => ListView(
          padding: insets,
          children: [
            RoomWatch(
              builder: (context, use) => SettingsSection(
                title: use.parts.isEmpty
                    ? 'Считаю место…'
                    : 'Занято ${Wording.bytes(use.total)} · свободно ${Wording.bytes(use.free)}',
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                    child: Column(
                      children: [
                        RoomBar(use),
                        const SizedBox(height: 10),
                        for (final MapEntry(key: part, value: size) in use.parts.entries)
                          if (size > 0) RoomLine(part, size),
                      ],
                    ),
                  ),
                  if ((use.parts[RoomPart.supply] ?? 0) > 0)
                    ActionRow(
                      title: 'Стереть запас просмотра фильмов',
                      onTap: () => unawaited(_services.films!.torrents.sweep().then((_) => use.measure())),
                    ),
                  ActionRow(
                    title: 'Очистить всё скачанное',
                    icon: Icons.delete_outline,
                    isDangerous: true,
                    onTap: library.size + _streams == 0
                        ? null
                        : () => unawaited(askToClearDownloads(context, streams: _streams).then((_) => _measure())),
                  ),
                  ActionRow(title: 'Очистить обложки', onTap: _pictures == 0 ? null : _dropPictures),
                ],
              ),
            ),
            SettingsSection(
              note:
                  'Пока ты смотришь, ролик докачивается целиком, чтобы играть без сети. Когда кэш упирается в лимит, '
                  'первыми удаляются давно просмотренные ролики. На телефоне всегда остаётся не меньше 3 ГБ свободного '
                  'места. Сохранённое вами в лимит не входит и само не удаляется.',
              children: [
                ChoiceRow(
                  title: 'Лимит кэша просмотра',
                  value: _services.settings.streamLimit,
                  options: {for (final limit in Settings.streamLimits) limit: '${limit ~/ 1024} ГБ'},
                  onChanged: _setLimit,
                ),
                ActionRow(
                  title: 'Очистить кэш просмотра',
                  isDangerous: true,
                  onTap: _streams == 0 ? null : () => unawaited(_dropStreams()),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
