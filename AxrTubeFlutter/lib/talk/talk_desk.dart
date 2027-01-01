import 'dart:io';

import '../core/saved_map.dart';
import 'talk_link.dart';
import 'talk_options.dart';
import 'talk_packs.dart';
import 'talk_shelf.dart';
import 'talk_text.dart';
import 'talker.dart';

/// Всё, что нужно экрану «Переводчик».
class TalkDesk {
  TalkDesk(this.talker, this.text);

  factory TalkDesk.open(
    Directory folder,
    TalkTools tools, {
    required int Function() favourite,
    required Future<String?> Function(String text) guess,
    required void Function(String text) onNotice,
    required void Function() onListen,
    TalkLink? link,
  }) {
    folder.createSync(recursive: true);
    final options = TalkOptions(SavedMap(File('${folder.path}/options.json'))), packs = TalkPacks(tools, options);
    final shelf = TalkShelf(Directory('${folder.path}/history'));
    return TalkDesk(
      Talker(link ?? SystemTalk(), packs, options, shelf, favourite: favourite, onNotice: onNotice, onListen: onListen),
      TalkText(packs, options, shelf, guess: guess, onNotice: onNotice),
    );
  }

  final Talker talker;
  final TalkText text;
}
