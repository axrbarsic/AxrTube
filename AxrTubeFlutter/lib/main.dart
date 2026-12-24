import 'package:flutter/material.dart';

import 'app/look.dart';
import 'app/services.dart';
import 'home/home_shell.dart';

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
    child: MaterialApp(title: 'AxrTube', theme: Look.theme, debugShowCheckedModeBanner: false, home: const HomeShell()),
  );
}
