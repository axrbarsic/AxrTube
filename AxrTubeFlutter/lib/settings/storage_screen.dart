import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../downloads/clear_downloads.dart';
import '../feed/wording.dart';
import '../home/chrome.dart';
import '../look/look.dart';
import 'rows.dart';

/// «Хранилище»: всё, что приложение держит на телефоне.
class StorageScreen extends StatefulWidget {
  const StorageScreen({super.key});

  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<StorageScreen> {
  late final Services _services = Scope.of(context);
  late int _pictures = _services.pictures.size;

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
            SettingsSection(
              title: 'Занято · ${Wording.bytes(library.size + _pictures)}',
              note:
                  'На телефоне всегда остаётся свободное место: если его мало, закачка останавливается и ждёт. '
                  'Сохранённое вами само не удаляется.',
              children: [
                SettingsRow(
                  title: 'Сохранённое',
                  icon: Icons.bookmark,
                  iconColor: Look.cached,
                  trailing: Text(Wording.bytes(library.size)),
                ),
                SettingsRow(
                  title: 'Обложки',
                  icon: Icons.image_outlined,
                  iconColor: Colors.orange,
                  trailing: Text(Wording.bytes(_pictures)),
                ),
                ActionRow(
                  title: 'Очистить всё скачанное',
                  icon: Icons.delete_outline,
                  isDangerous: true,
                  onTap: library.size == 0 ? null : () => unawaited(askToClearDownloads(context)),
                ),
                ActionRow(title: 'Очистить обложки', onTap: _pictures == 0 ? null : _dropPictures),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
