import 'package:flutter/material.dart';

import '../feed/video.dart';
import 'transcript_view.dart';

/// Стенограмма ролика, который сейчас не играет.
class TranscriptScreen extends StatelessWidget {
  const TranscriptScreen({required this.video, super.key});

  final Video video;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(video.title)),
    body: TranscriptView(videoId: video.id),
  );
}
