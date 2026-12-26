import '../account/account.dart';
import 'feeds.dart';
import 'news.dart';

/// Тихо заглядывает в подписки, когда приложение открыли: точка на вкладке появляется сама.
class NewsCheck {
  NewsCheck(this._feeds, this._news, this._account, {required this._isAllowed});

  static const _interval = Duration(minutes: 15);

  final Feeds _feeds;
  final SubscriptionNews _news;
  final Account _account;

  /// В боевом режиме на платной сети лишних запросов нет.
  final Future<bool> Function() _isAllowed;
  DateTime? _checkedAt;
  bool _isBusy = false;

  /// Подписки гостя собираются из каждого канала отдельно: ради точки это слишком дорого.
  Future<void> run() async {
    final last = _checkedAt, now = DateTime.now();
    if (!_account.isSignedIn || _isBusy || last != null && now.difference(last) < _interval) return;
    _isBusy = true;
    try {
      if (!await _isAllowed()) return;
      final page = await _feeds.subscriptions();
      _news.receive(page.videos, isAccount: true);
      _checkedAt = now;
    } on Exception {
      // узнаем, когда откроют ленту
    } finally {
      _isBusy = false;
    }
  }
}
