import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import '../app/services.dart';
import '../dub/dub_link.dart';
import 'app_update.dart';

extension StartUpdate on Services {
  /// Только телефон с Android: на iPhone и телевизор версии ставит Mac.
  void startUpdate(Directory folder) {
    final fresh = update = AppUpdate(
      Directory('${folder.path}/update'),
      http.Client(),
      SystemDub().hash,
      device.install,
      memory,
    );
    Future<void> look() async {
      await fresh.check();
      if (fresh.takeNews() case final news?) {
        toasts.show(
          'Вышла версия ${news.version}',
          time: const Duration(seconds: 10),
          action: ('Обновить', () => unawaited(fresh.update())),
        );
      }
    }

    AppLifecycleListener(onShow: () => unawaited(look()));
    unawaited(look());
  }
}
