import 'package:flutter/material.dart';

import '../feed/video.dart';
import '../look/pictures.dart';
import '../look/press.dart';
import '../watch/end_cards.dart';

/// Заставки поверх картинки, там, где их поставил автор.
class EndCardsLayer extends StatelessWidget {
  const EndCardsLayer({required this.cards, required this.onOpen, super.key});

  final List<EndCard> cards;
  final ValueChanged<Video> onOpen;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, area) => AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: Stack(
        key: ValueKey(cards.map((card) => card.videoId).join()),
        fit: StackFit.expand,
        children: [for (final card in cards) _place(card, area.biggest)],
      ),
    ),
  );

  Widget _place(EndCard card, Size area) {
    final width = area.width * card.width / 100;
    return Positioned(
      left: area.width * card.left / 100,
      top: area.height * card.top / 100,
      width: width,
      height: width / card.aspect,
      child: Press(
        onTap: () => onOpen(Video(id: card.videoId, title: card.title)),
        child: Semantics(
          label: 'Следующее видео: ${card.title}',
          child: Container(
            clipBehavior: Clip.antiAlias,
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0x66FFFFFF)),
            ),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), color: const Color(0x66888888)),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (card.picture case final link?) Picture([link], isCover: true),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(5),
                    color: const Color(0xA6000000),
                    child: Text(
                      card.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
