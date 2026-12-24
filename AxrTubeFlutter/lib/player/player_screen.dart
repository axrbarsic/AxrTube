import 'package:flutter/material.dart';

import '../app/look.dart';
import '../app/services.dart';
import '../effects/waves_view.dart';
import '../feed/video_card.dart';
import '../transcript/transcript_view.dart';
import 'playback.dart';
import 'player_controls.dart';

enum _Page { effect, transcript, queue }

/// Раскрытый плеер: эффект на весь экран, поверх него стенограмма или очередь.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  final _frames = ValueNotifier('');
  _Page _page = _Page.effect;

  @override
  void dispose() {
    _frames.dispose();
    super.dispose();
  }

  void _show(_Page page) => setState(() => _page = _page == page ? _Page.effect : page);

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), playback = services.playback;
    return Scaffold(
      backgroundColor: Colors.black,
      body: ListenableBuilder(
        listenable: playback,
        builder: (context, _) {
          final video = playback.current;
          if (video == null) return const SizedBox.shrink();
          return Stack(
            fit: StackFit.expand,
            children: [
              ValueListenableBuilder(
                valueListenable: playback.state,
                builder: (_, state, _) => WavesView(
                  sound: playback.player.spectrum,
                  isPlaying: state.isPlaying,
                  onFrames: (shown, late, rate, sharpness) => _frames.value =
                      '$shown к/с из ${rate.round()}, опоздало $late, чёткость ${(sharpness * 100).round()} %',
                ),
              ),
              if (_page != _Page.effect) const ColoredBox(color: Color(0x99000000)),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _TopBar(page: _page, onShow: _show),
                      if (playback.withPicture) _Picture(playback: playback),
                      Expanded(child: _middle(playback)),
                      if (services.memory['frames'] == true)
                        ValueListenableBuilder(
                          valueListenable: _frames,
                          builder: (_, text, _) => Text(text, style: const TextStyle(color: Look.quiet, fontSize: 12)),
                        ),
                      if (playback.problem case final problem?) _Problem(text: problem, playback: playback),
                      const SizedBox(height: 8),
                      Text(
                        video.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        video.channel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Look.quiet),
                      ),
                      PlayerControls(playback: playback),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _middle(Playback playback) => switch (_page) {
    _Page.effect => const SizedBox.expand(),
    _Page.transcript => TranscriptView(videoId: playback.current!.id),
    _Page.queue => ListView.builder(
      itemExtent: VideoCard.height,
      itemCount: playback.queue.length,
      itemBuilder: (context, index) => ListTile(
        title: Text(playback.queue[index].title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(playback.queue[index].channel, maxLines: 1),
        textColor: playback.queue[index].id == playback.current?.id ? Look.mint : null,
        onTap: () => playback.open(playback.queue[index]),
      ),
    ),
  };
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.page, required this.onShow});

  final _Page page;
  final void Function(_Page) onShow;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        icon: const Icon(Icons.keyboard_arrow_down, size: 32),
        tooltip: 'Свернуть',
        onPressed: () => Navigator.of(context).pop(),
      ),
      const Spacer(),
      IconButton(
        icon: const Icon(Icons.notes),
        tooltip: 'Стенограмма',
        color: page == _Page.transcript ? Look.mint : null,
        onPressed: () => onShow(_Page.transcript),
      ),
      IconButton(
        icon: const Icon(Icons.queue_music),
        tooltip: 'Очередь',
        color: page == _Page.queue ? Look.mint : null,
        onPressed: () => onShow(_Page.queue),
      ),
    ],
  );
}

class _Picture extends StatelessWidget {
  const _Picture({required this.playback});

  final Playback playback;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: playback.state,
    builder: (_, state, _) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.4),
      child: Center(
        child: AspectRatio(
          aspectRatio: state.picture?.aspect ?? 16 / 9,
          child: state.picture == null
              ? const ColoredBox(color: Colors.black)
              : Texture(textureId: state.picture!.texture),
        ),
      ),
    ),
  );
}

class _Problem extends StatelessWidget {
  const _Problem({required this.text, required this.playback});

  final String text;
  final Playback playback;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(text, maxLines: 3)),
      TextButton(onPressed: () => playback.open(playback.current!), child: const Text('Повторить')),
    ],
  );
}
