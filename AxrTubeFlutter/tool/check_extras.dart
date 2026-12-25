// Проверяет вживую заставки в конце ролика и перевод субтитров.
// ignore_for_file: avoid_print
import 'package:axrtube/core/json.dart';
import 'package:axrtube/youtube/client_profile.dart';
import 'package:axrtube/youtube/innertube.dart';
import 'package:axrtube/youtube/player_info.dart';
import 'package:http/http.dart' as http;

Future<void> main(List<String> ids) async {
  final client = http.Client(), tube = InnerTube(client);
  for (final id in ids.isEmpty ? ['dQw4w9WgXcQ', 'aircAruvnKk'] : ids) {
    for (final profile in [ClientProfile.safari, ClientProfile.vision, ClientProfile.tv, ClientProfile.android]) {
      final web = await tube.playerAnswer(id, profile);
      print('$id ${profile.name}: ${web['playabilityStatus']['status'].string}, заставок ${_cards(web)}');
    }
    for (final profile in [ClientProfile.vision, ClientProfile.quest, ClientProfile.android]) {
      try {
        final tracks = CaptionTrack.readAll(await tube.playerAnswer(id, profile));
        final track = tracks.where((track) => track.language.startsWith('en')).firstOrNull;
        if (track == null) {
          print('  ${profile.name}: английских субтитров нет (${tracks.length})');
          continue;
        }
        final link = track.url.replace(queryParameters: {...track.url.queryParameters, 'tlang': 'ru'});
        final answer = await client.get(link);
        print('  ${profile.name}: перевод ${answer.statusCode}, ${answer.body.length} знаков');
      } on Exception catch (error) {
        print('  ${profile.name}: $error');
      }
    }
  }
  client.close();
}

int _cards(Json answer) => answer.at(['endscreen', 'endscreenRenderer', 'elements']).list.length;
