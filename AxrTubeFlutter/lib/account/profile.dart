import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/json.dart';
import '../core/saved_map.dart';
import '../youtube/client_profile.dart';
import '../youtube/innertube.dart';
import '../journal/journal.dart';
import 'account.dart';

/// Имя и картинка вошедшего человека. Последние известные видны и без сети.
class Profile extends ChangeNotifier {
  Profile(this._account, this._tube, this._memory) {
    _wasSignedIn = _account.isSignedIn;
    _account.addListener(_changed);
  }

  final Account _account;
  final InnerTube _tube;
  final SavedMap _memory;
  late bool _wasSignedIn;

  String get name => _memory['accountName'] as String? ?? 'Аккаунт';
  Uri? get picture => switch (_memory['accountPicture']) {
    final String link => Uri.tryParse(link),
    _ => null,
  };

  /// Общее для всех телефонов этого человека; по сети не ходит. `null` — в аккаунт не вошли или он ещё не узнан.
  String? get key => _account.isSignedIn ? _memory['accountKey'] as String? : null;

  void _changed() {
    if (_wasSignedIn == _account.isSignedIn) return;
    _wasSignedIn = _account.isSignedIn;
    if (_wasSignedIn) {
      unawaited(load());
    } else {
      _keep(null, null, null);
    }
  }

  Future<void> load() async {
    try {
      final token = await _tube.token();
      if (token == null) return;
      final answer = await _tube.send('account/accounts_list', ClientProfile.tv, const {
        'accountReadMask': {'returnOwner': true, 'returnBrandAccounts': true, 'returnPersonaAccounts': false},
      }, account: token);
      if (read(answer) case (final name, final picture, final key)? when _account.isSignedIn) {
        _keep(name, picture, key);
      }
    } on Exception catch (error) {
      const AppLog('Account').notice('Имя аккаунта неизвестно: $error');
    }
  }

  static (String, Uri?, String?)? read(Json answer) {
    final items = answer.all('accountItem');
    final chosen = items.where((item) => item['isSelected'].isTrue).firstOrNull ?? items.firstOrNull;
    final name = chosen?['accountName'].text;
    if (name == null) return null;
    final picture = chosen!['accountPhoto'].picture, id = chosen.first('obfuscatedGaiaId').string;
    // Размер картинки YouTube дописывает после «=», а сервер выбирает каждый раз свой.
    return (name, picture, id ?? picture?.path.split('=').first);
  }

  void _keep(String? name, Uri? picture, String? key) {
    _memory.addAll({'accountKey': key, 'accountName': name, 'accountPicture': picture == null ? null : '$picture'});
    notifyListeners();
  }

  @override
  void dispose() {
    _account.removeListener(_changed);
    super.dispose();
  }
}
