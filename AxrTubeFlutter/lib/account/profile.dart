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

  void _changed() {
    if (_wasSignedIn == _account.isSignedIn) return;
    _wasSignedIn = _account.isSignedIn;
    if (_wasSignedIn) {
      unawaited(load());
    } else {
      _keep(null, null);
    }
  }

  Future<void> load() async {
    try {
      final token = await _tube.token();
      if (token == null) return;
      final answer = await _tube.send('account/accounts_list', ClientProfile.tv, const {
        'accountReadMask': {'returnOwner': true, 'returnBrandAccounts': true, 'returnPersonaAccounts': false},
      }, account: token);
      if (read(answer) case (final name, final picture)? when _account.isSignedIn) _keep(name, picture);
    } on Exception catch (error) {
      const AppLog('Account').notice('Имя аккаунта неизвестно: $error');
    }
  }

  static (String, Uri?)? read(Json answer) {
    final items = answer.all('accountItem');
    final chosen = items.where((item) => item['isSelected'].isTrue).firstOrNull ?? items.firstOrNull;
    final name = chosen?['accountName'].text;
    return name == null ? null : (name, chosen!['accountPhoto'].picture);
  }

  void _keep(String? name, Uri? picture) {
    _memory.addAll({'accountName': name, 'accountPicture': picture == null ? null : '$picture'});
    notifyListeners();
  }

  @override
  void dispose() {
    _account.removeListener(_changed);
    super.dispose();
  }
}
