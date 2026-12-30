import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../app/services.dart';
import 'web_shield.dart';

extension StartShield on Services {
  /// Списки рекламы приходят заранее, но после всего, что нужно на первом экране.
  void startShield(Directory folder) {
    final mine = shield = WebShield(folder, memory, http.Client());
    Timer(const Duration(seconds: 15), () => unawaited(mine.wake()));
  }
}
