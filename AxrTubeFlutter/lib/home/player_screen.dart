import 'package:flutter/material.dart';

import '../effects/waves_view.dart';
import 'find_video_model.dart';

/// Единственный экран пробы: ссылка, эффект во весь экран, кнопки и счётчик кадров.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({required this.model, super.key});

  final FindVideoModel model;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  final _link = TextEditingController();
  final _frames = ValueNotifier('');

  @override
  void dispose() {
    _link.dispose();
    _frames.dispose();
    super.dispose();
  }

  void _play() {
    FocusScope.of(context).unfocus();
    widget.model.play(_link.text);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    resizeToAvoidBottomInset: false,
    body: ListenableBuilder(
      listenable: widget.model,
      builder: (context, _) {
        final model = widget.model;
        return Stack(
          fit: StackFit.expand,
          children: [
            WavesView(
              sound: model.player.spectrum,
              isPlaying: model.playback.isPlaying,
              onFrames: (shown, late, rate, sharpness) => _frames.value =
                  '$shown к/с из ${rate.round()}, опоздало $late, чёткость ${(sharpness * 100).round()} %',
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _link,
                      decoration: const InputDecoration(
                        labelText: 'Ссылка на ролик',
                        border: OutlineInputBorder(),
                        filled: true,
                      ),
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      onSubmitted: (_) => _play(),
                    ),
                    const SizedBox(height: 8),
                    FilledButton(onPressed: model.isSearching ? null : _play, child: const Text('Слушать')),
                    if (model.problem case final problem?)
                      Padding(padding: const EdgeInsets.only(top: 8), child: Text(problem)),
                    const Spacer(),
                    ValueListenableBuilder(valueListenable: _frames, builder: (_, text, _) => Text(text)),
                    if (model.source != null) _Controls(model: model),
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

class _Controls extends StatelessWidget {
  const _Controls({required this.model});

  final FindVideoModel model;

  @override
  Widget build(BuildContext context) {
    final playback = model.playback;
    final total = (playback.duration ?? model.source!.info.duration).inMilliseconds;
    final position = playback.position.inMilliseconds.clamp(0, total);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(model.source!.info.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        if (total > 0)
          Slider(
            max: total * 1.0,
            value: position * 1.0,
            onChanged: (value) => model.player.seek(Duration(milliseconds: value.round())),
          ),
        IconButton.filled(
          iconSize: 40,
          tooltip: playback.isPlaying ? 'Пауза' : 'Играть',
          onPressed: model.player.toggle,
          icon: Icon(playback.isPlaying ? Icons.pause : Icons.play_arrow),
        ),
      ],
    );
  }
}
