import 'package:flutter/material.dart';

import '../home/chrome.dart';
import 'films_screen.dart';

/// Раздел «Фильмы» на Mac.
class FilmsTab extends StatelessWidget {
  const FilmsTab({super.key});

  @override
  Widget build(BuildContext context) => TabPage(builder: (_, insets) => FilmsPage(insets: insets));
}
