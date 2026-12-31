import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../dub/dub_note.dart';

/// Знак AXR в углу телевизора: ролик сейчас говорит по-русски нашим переводом. Слева вверху у роликов часто
/// свои надписи, поэтому угол правый. По краям запас: часть телевизоров их срезает.
class TvBadge extends StatelessWidget {
  const TvBadge(this.talks, {super.key});

  /// `null` — перевода нет, `true` — голос прямо сейчас говорит.
  final ValueListenable<bool?> talks;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: talks,
    builder: (_, isTalking, _) => isTalking == null
        ? const SizedBox.shrink()
        : Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 27, horizontal: 48),
              child: DubBadge(text: 'По-русски', isOn: true, isTalking: isTalking, zoom: 1.4),
            ),
          ),
  );
}
