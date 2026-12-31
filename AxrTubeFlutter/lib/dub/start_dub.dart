import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../app/services.dart';
import 'dub.dart';
import 'dub_link.dart';
import 'interpreter.dart';
import 'voice_pack.dart';

extension StartDub on Services {
  void startDub(Directory folder) {
    final link = SystemDub();
    // Свой клиент: голос не идёт в счёт трафика роликов.
    final pack = VoicePack(Directory('${folder.path}/voice'), http.Client(), link.hash);
    dub = Dub(
      playback,
      transcripts,
      settings,
      link,
      pack,
      // iPhone переводит сам, система умеет это без докачки.
      interpreter: Platform.isAndroid
          ? Interpreter(Directory('${folder.path}/interpreter'), http.Client(), link)
          : null,
      onNotice: (text) => toasts.show(text),
    );
    unawaited(dub!.look());
  }
}
