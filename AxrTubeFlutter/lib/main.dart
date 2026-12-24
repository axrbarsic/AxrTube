import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'home/find_video_model.dart';
import 'home/find_video_screen.dart';
import 'youtube/innertube.dart';
import 'youtube/source_resolver.dart';

void main() {
  final client = http.Client();
  final resolver = SourceResolver(InnerTube(client), client);
  runApp(AxrTubeApp(model: FindVideoModel(resolver.resolve)));
}

class AxrTubeApp extends StatelessWidget {
  const AxrTubeApp({required this.model, super.key});

  final FindVideoModel model;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'AxrTube',
    theme: ThemeData(colorSchemeSeed: Colors.red, brightness: Brightness.dark),
    home: FindVideoScreen(model: model),
  );
}
