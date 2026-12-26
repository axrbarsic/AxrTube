import 'package:flutter/material.dart';

import '../app/services.dart';
import '../feed/marks.dart';
import '../feed/video.dart';
import '../look/pictures.dart';
import '../look/press.dart';
import '../watch/end_cards.dart';
import 'playback_view.dart';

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
        children: [for (final card in cards) _place(context, card, area.biggest)],
      ),
    ),
  );

  Widget _place(BuildContext context, EndCard card, Size area) {
    final width = area.width * card.width / 100, video = Video(id: card.videoId, title: card.title);
    final watched = Scope.of(context).playback.watched(video);
    return Positioned(
      left: area.width * card.left / 100,
      top: area.height * card.top / 100,
      width: width,
      height: width / card.aspect,
      child: Press(
        onTap: () => onOpen(video),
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
                if (watched != null)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: WatchedBar(part: watched.fraction),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
