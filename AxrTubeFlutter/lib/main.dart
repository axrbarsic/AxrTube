import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'home/find_video_model.dart';
import 'home/player_screen.dart';
import 'player/player.dart';
import 'youtube/innertube.dart';
import 'youtube/source_resolver.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final client = http.Client();
  final resolver = SourceResolver(InnerTube(client), client);
  runApp(AxrTubeApp(model: FindVideoModel(resolver.resolve, SystemPlayer())));
}

class AxrTubeApp extends StatelessWidget {
  const AxrTubeApp({required this.model, super.key});

  final FindVideoModel model;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'AxrTube',
    theme: ThemeData(colorSchemeSeed: Colors.green, brightness: Brightness.dark),
    home: PlayerScreen(model: model),
  );
}
