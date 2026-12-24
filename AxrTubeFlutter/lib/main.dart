import 'package:flutter/material.dart';

import 'app/look.dart';
import 'app/services.dart';
import 'home/home_shell.dart';
import 'player/floating_picture.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(AxrTubeApp(services: await Services.start()));
}

class AxrTubeApp extends StatelessWidget {
  const AxrTubeApp({required this.services, super.key});

  final Services services;

  @override
  Widget build(BuildContext context) => Scope(
    services: services,
    child: MaterialApp(
      title: 'AxrTube',
      theme: Look.theme,
      debugShowCheckedModeBanner: false,
      builder: (_, child) => FloatingPicture(child: child!),
      home: const HomeShell(),
    ),
  );
}
