import 'package:flutter/material.dart';

import '../app/services.dart';
import 'dub.dart';

/// В углу видео: что русский голос делает, пока ещё молчит. Заговорил — надпись ушла.
class DubNote extends StatelessWidget {
  const DubNote({super.key});

  static String? textOf(Dub dub) => switch (dub.stage) {
    DubStage.fetching => 'Русский голос: качаю переводчик ${((dub.interpreter?.part ?? 0) * 100).floor()}%',
    DubStage.preparing => 'Русский голос: сейчас заговорит…',
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final dub = Scope.of(context).dub;
    if (dub == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: ListenableBuilder(
        listenable: Listenable.merge([dub, ?dub.interpreter]),
        builder: (_, _) => switch (textOf(dub)) {
          final text? => Align(
            alignment: Alignment.topLeft,
            child: Container(
              margin: const EdgeInsets.all(10),
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 10),
              decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(14)),
              child: Text(
                text,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          null => const SizedBox.shrink(),
        },
      ),
    );
  }
}
