/// Номер ролика из ссылки YouTube или сам номер.
String? videoIdFrom(String input) {
  final text = input.trim();
  final id = RegExp(r'^[\w-]{11}$');
  if (id.hasMatch(text)) return text;
  final link = Uri.tryParse(text.contains('://') ? text : 'https://$text');
  if (link == null) return null;
  final host = link.host.replaceFirst(RegExp(r'^(www|m|music)\.'), '');
  final parts = link.pathSegments;
  final found = switch (host) {
    'youtu.be' => parts.firstOrNull,
    'youtube.com' when parts.length > 1 && const {'shorts', 'live', 'embed', 'v'}.contains(parts.first) => parts[1],
    'youtube.com' => link.queryParameters['v'],
    _ => null,
  };
  return found != null && id.hasMatch(found) ? found : null;
}
