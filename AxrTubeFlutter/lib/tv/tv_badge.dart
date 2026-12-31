import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../dub/dub_note.dart';

/// Знак AXR в углу телевизора: ролик сейчас говорит по-русски нашим переводом. Слева вверху у роликов часто
/// свои надписи, поэтому угол правый. По краям запас: часть телевизоров их срезает.
class TvBadge extends StatelessWidget {
  const TvBadge(this.talks, this.isLost, {super.key});

  /// `null` — перевода нет, `true` — голос прямо сейчас говорит.
  final ValueListenable<bool?> talks;

  /// Телефон, который переводил, пропал.
  final ValueListenable<bool> isLost;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([talks, isLost]),
    builder: (_, _) => talks.value == null && !isLost.value
        ? const SizedBox.shrink()
        : Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 27, horizontal: 48),
              child: DubBadge(
                text: isLost.value ? 'Перевод прервался. Откройте AxrTube на телефоне' : 'По-русски',
                isOn: !isLost.value,
                isTalking: talks.value ?? false,
                zoom: 1.4,
              ),
            ),
          ),
  );
}
