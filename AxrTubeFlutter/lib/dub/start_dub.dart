import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import '../app/services.dart';
import '../crowd/crowd.dart';
import '../downloads/sound_download.dart';
import '../downloads/track_pull.dart';
import '../player/playback_view.dart';
import '../stress/stress.dart';
import '../stress/stressed_dub.dart';
import '../tale/tale_desk.dart';
import '../tale/tale_link.dart';
import '../tale/tale_shelf.dart';
import '../tale/tale_studio.dart';
import '../talk/talk_desk.dart';
import '../tv/tv_hold.dart';
import '../youtube/source_resolver.dart';
import 'dub.dart';
import 'dub_link.dart';
import 'dub_words.dart';
import 'ears.dart';
import 'interpreter.dart';
import 'voice_pack.dart';

extension StartDub on Services {
  /// Что говорит русский голос: свой или присланный телефоном.
  DubWords? get voiceWords => isTv ? tvHost.voice?.words : dub?.words;

  void startDub(Directory folder) {
    final system = SystemDub(), stress = Stress(Directory('${folder.path}/stress'), http.Client(), system.hash);
    final link = StressedDub(system, stress);
    // Свой клиент: голос не идёт в счёт трафика роликов.
    final pack = VoicePack(Directory('${folder.path}/voice'), http.Client(), link.hash);
    final interpreter = Interpreter(Directory('${folder.path}/interpreter'), http.Client(), link);
    final crowd = Crowd(Directory('${folder.path}/crowd'), http.Client(), SystemCrowd(), link.hash);
    final ears = Ears(
      Directory('${folder.path}/ears'),
      http.Client(),
      SystemEars(),
      link.blob,
      _soundTaker(Directory('${folder.path}/hearing')),
    );
    dub = Dub(
      playback,
      transcripts,
      settings,
      link,
      pack,
      interpreter: interpreter,
      ears: ears,
      stress: stress,
      crowd: crowd,
      onNotice: (text) => toasts.show(text),
      tellTv: tv.whisper,
      canTvTalk: () => tv.shownMode?['voice'] == true,
    );
    tvHold = TvHold(
      playback,
      isTalking: () => settings.russianVoice && pack.isReady && tv.shownMode?['voice'] == true,
      keep: link.hold,
      // Свёрнутому приложению Bluetooth больше не нужен.
      onChange: () => air?.refresh(),
    );
    final reader = SystemTale(device);
    tale = TaleStudio(
      reader,
      pack,
      interpreter,
      stress,
      TaleShelf(Directory('${folder.path}/tales')),
      TaleDesk(Directory('${folder.path}/tales/task')),
      device.freeSpace,
    );
    final studio = tale!
      ..mustRest = _isAsideOnIphone
      ..mustYield = (() => _isAsideOnIphone() ? dub!.isAtWork : dub!.isHungry)
      ..onReady = (film) => toasts.show('Видео готово', action: ('Смотреть', () => unawaited(tale?.watch(film))));
    // Начатое видео продолжаем сами, но сначала даём открыться ленте.
    if (studio.isUnfinished) unawaited(Future<void>.delayed(const Duration(seconds: 5), studio.wake));
    // Живой переводчик пока только на Android: на iPhone его часть ещё не готова.
    if (Platform.isAndroid && !isTv) {
      unawaited(crowd.look());
      talk = TalkDesk.open(
        Directory('${folder.path}/talk'),
        (ears: ears, interpreter: interpreter, voice: pack, stress: stress, crowd: crowd),
        favourite: () => settings.voice,
        guess: reader.language,
        onNotice: (text) => toasts.show(text),
        onListen: () => unawaited(playback.pause()),
      );
      // Раньше переключателей было два. Кто выключил хоть один, у того людей и не различаем.
      final options = talk!.talker.options;
      if (options.knowsPeople != settings.manyVoices) options.knowsPeople = settings.manyVoices = false;
    }
    unawaited(dub!.look(isUnmetered: device.isUnmetered));
  }

  /// Свёрнутое приложение, которое долго занимает процессор, iPhone закрывает.
  static bool _isAsideOnIphone() =>
      Platform.isIOS && WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused;

  /// Звук ролика целиком: скачанный раньше или самый лёгкий с YouTube. Нужен один раз, поэтому лежит отдельно.
  TakeSound _soundTaker(Directory folder) {
    void clear() {
      if (folder.existsSync()) folder.deleteSync(recursive: true);
    }

    clear();
    File? last;
    final client = http.Client(), resolver = SourceResolver(tube, client);
    final loader = SoundDownload(
      folder,
      device,
      client,
      (id) => resolver.resolve(id, audioOnly: true, lightest: true, forSaving: true),
      Future<void>.delayed,
      (_) async => '',
      TrackPull.apart((_) {}, calm),
    );
    return (video, {required isCancelled, required onPart}) async {
      if (library[video.id] case final saved?) return saved.file;
      if (last case final known? when known.path.contains('/${video.id}.') && known.existsSync()) {
        return known;
      }
      clear();
      folder.createSync(recursive: true);
      final saved = await loader.save(
        DownloadOrder(
          video: video,
          isCancelled: isCancelled,
          isFresh: () => false,
          // Звук часового ролика весит около 20 МБ. Длиннее — только по Wi-Fi.
          isWifiOnly: () => (video.duration ?? Duration.zero) > const Duration(hours: 1),
          onProgress: (part, _) => onPart(part),
          hands: () => 3,
          mustYield: () => playback.needsNetwork,
        ),
      );
      return last = saved?.file;
    };
  }
}
