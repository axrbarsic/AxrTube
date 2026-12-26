import 'package:flutter/material.dart';

import '../app/services.dart';
import '../feed/marks.dart';
import '../feed/video.dart';
import '../feed/wording.dart';
import '../look/halo.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import '../look/press.dart';
import '../player/playback.dart';
import 'shorts_pager.dart';

/// Полка Shorts внутри ленты.
class ShortsShelf extends StatelessWidget {
  const ShortsShelf({required this.videos, super.key});

  final List<Video> videos;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: look.chip, width: 4)),
      ),
      child: Column(
        spacing: 10,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              spacing: 8,
              children: [
                const Icon(Icons.video_library, size: 22, color: Look.brandRed),
                Text(
                  'Shorts',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: look.primary),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 298,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: videos.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) => SizedBox(
                width: 168,
                child: ShortTile(video: videos[index], onTap: () => openShorts(context, videos, videos[index])),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Вертикальная обложка с названием и просмотрами.
class ShortTile extends StatelessWidget {
  const ShortTile({required this.video, required this.onTap, this.isSmall = false, super.key});

  final Video video;
  final VoidCallback onTap;

  /// На странице канала плитки мельче и без названия.
  final bool isSmall;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), watched = Scope.of(context).playback.watched(video), views = video.views;
    return Press(
      onTap: onTap,
      label: video.title,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(isSmall ? 0 : 8),
        child: ColoredBox(
          color: look.placeholder,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Picture(video.covers, isCover: true),
              Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: EdgeInsets.all(isSmall ? 6 : 8),
                  child: DefaultTextStyle.merge(
                    style: TextStyle(color: isSmall ? Colors.white : look.previewTitle, fontWeight: FontWeight.w600),
                    child: HaloStyle(
                      shades: const [Shadow(color: Color(0xB3000000), blurRadius: 6)],
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          if (!isSmall)
                            Halo(
                              child: Text(
                                video.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 14),
                              ),
                            ),
                          if (views != null)
                            Halo(
                              child: Text(
                                Wording.views(views),
                                style: TextStyle(fontSize: 12, fontWeight: isSmall ? null : FontWeight.w400),
                              ),
                            ),
                        ],
                      ),
                    ),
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
    );
  }
}
