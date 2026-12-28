/// Что набрали в строке браузера: адрес сайта или слова для поиска.
abstract final class WebAddress {
  static final _host = RegExp(r'^[^\s/?#@]+\.[^\s/?#.@\d][^\s/?#.@]*\.?(:\d+)?([/?#]|$)');
  static final _numbers = RegExp(r'^(\d{1,3}\.){3}\d{1,3}(:\d+)?([/?#]|$)');

  /// `null` — строка пустая.
  static String? from(String typed) {
    final text = typed.trim();
    if (text.isEmpty) return null;
    if (RegExp('^https?://', caseSensitive: false).hasMatch(text)) return text;
    if (!text.contains(' ') && (_host.hasMatch(text) || _numbers.hasMatch(text))) return 'https://$text';
    return '${Uri.https('www.google.com', '/search', {'q': text})}';
  }

  /// Коротко, как в строке адреса: без «www».
  static String site(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    return host.startsWith('www.') ? host.substring(4) : host;
  }

  static bool isSafe(String url) => url.startsWith('https:');
}
