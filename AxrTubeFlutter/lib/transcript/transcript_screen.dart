import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/services.dart';
import '../feed/video.dart';
import '../look/look.dart';
import '../look/press.dart';
import '../look/touch.dart';
import '../youtube/errors.dart';
import 'transcript_book.dart';

/// Полный текст ролика поверх всего; звук под ним играет дальше.
void openTranscript(BuildContext context, Video video) => unawaited(
  Navigator.of(
    context,
    rootNavigator: true,
  ).push(MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => TranscriptScreen(video: video))),
);

class TranscriptScreen extends StatefulWidget {
  const TranscriptScreen({required this.video, super.key});

  final Video video;

  @override
  State<TranscriptScreen> createState() => _TranscriptScreenState();
}

class _TranscriptScreenState extends State<TranscriptScreen> {
  // Экран могли закрыть раньше ответа: тогда об отказе говорить уже некому.
  late Future<TranscriptBook> _book = _load()..ignore();
  bool _isCopied = false;

  Future<TranscriptBook> _load() async {
    final transcripts = Scope.of(context).transcripts, id = widget.video.id, cues = await transcripts.of(id);
    return TranscriptBook.of(widget.video, cues, code: transcripts.languageOf(id));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      toolbarHeight: 50,
      title: const Text('Стенограмма'),
      leading: IconButton(
        icon: const Icon(Icons.close),
        tooltip: 'Закрыть',
        onPressed: () => Navigator.of(context).pop(),
      ),
    ),
    body: FutureBuilder(
      future: _book,
      builder: (context, answer) => switch (answer) {
        AsyncSnapshot(connectionState: != ConnectionState.done) => const _Status(
          icon: Icons.menu_book,
          title: 'Собираем стенограмму',
          detail: 'Получаем полную дорожку субтитров и убираем повторы.',
        ),
        AsyncSnapshot(:final data?) when data.sections.isNotEmpty => _ready(data),
        AsyncSnapshot(:final error) => _Status(
          icon: Icons.closed_caption_disabled_outlined,
          title: error == null || error is Unavailable ? 'Стенограмма недоступна' : 'Не удалось получить стенограмму',
          detail: switch (error) {
            null || Unavailable() => 'У этого ролика нет русской или английской дорожки субтитров YouTube.',
            TooMany() => error.message,
            _ => 'Повторите загрузку субтитров или подготовку текста.',
          },
          onRetry: () => setState(() {
            Scope.of(context).transcripts.allowOnce();
            _book = _load()..ignore();
          }),
        ),
      },
    ),
  );

  Future<void> _save(TranscriptBook book) async {
    final services = Scope.of(context), title = widget.video.title.replaceAll(RegExp(r'[\\/:*?"<>|\n]'), ' ').trim();
    try {
      final text = book.markdown(at: DateTime.now());
      final isSaved = await services.device.save(
        text,
        name: '${title.isEmpty ? 'Стенограмма' : title}.md',
        type: 'text/markdown',
      );
      if (isSaved) services.toasts.show('Стенограмма сохранена');
    } on PlatformException {
      services.toasts.show('Не удалось сохранить файл');
    }
  }

  Widget _ready(TranscriptBook book) {
    final look = Look.of(context);
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(width: 0.5, color: look.divider)),
          ),
          child: Column(
            spacing: 8,
            children: [
              _MainButton(
                icon: _isCopied ? Icons.check_circle : Icons.copy,
                title: _isCopied ? 'Скопировано' : 'Копировать всё',
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: book.text(at: DateTime.now())));
                  Touch.success();
                  if (mounted) setState(() => _isCopied = true);
                },
              ),
              _MainButton(
                icon: Icons.save_alt,
                title: 'Сохранить Markdown',
                isMain: false,
                onTap: () => unawaited(_save(book)),
              ),
            ],
          ),
        ),
        Expanded(
          child: SelectionArea(
            child: ListView.builder(
              padding: EdgeInsets.fromLTRB(20, 22, 20, 32 + MediaQuery.viewPaddingOf(context).bottom),
              itemCount: book.sections.length + 1,
              itemBuilder: (_, index) => index == 0
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 20,
                      children: [
                        Text(
                          book.video.title,
                          style: const TextStyle(fontSize: 22, height: 28 / 22, fontWeight: FontWeight.bold),
                        ),
                        Text(book.language, style: TextStyle(fontSize: 15, color: look.secondary)),
                      ],
                    )
                  : _section(look, book.sections[index - 1]),
            ),
          ),
        ),
      ],
    );
  }

  Widget _section(Look look, Section section) => Padding(
    padding: const EdgeInsets.only(top: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [
        Text(
          TranscriptBook.stamp(section.start),
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: look.accent),
        ),
        for (final paragraph in section.paragraphs)
          Text(paragraph.text, style: const TextStyle(fontSize: 17, height: 22 / 17)),
      ],
    ),
  );
}

class _MainButton extends StatelessWidget {
  const _MainButton({required this.icon, required this.title, required this.onTap, this.isMain = true});

  final bool isMain;
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Press(
      onTap: onTap,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        decoration: BoxDecoration(
          color: isMain ? look.chipSelected : look.chip,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 8,
          children: [
            Icon(icon, size: 20, color: isMain ? look.chipSelectedText : look.primary),
            Text(
              title,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: isMain ? look.chipSelectedText : look.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Карточка состояния: «собираем», «недоступна» и подобные. Без [onRetry] работа ещё идёт.
class _Status extends StatelessWidget {
  const _Status({required this.icon, required this.title, required this.detail, this.onRetry});

  final IconData icon;
  final String title, detail;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
        padding: const EdgeInsets.all(28),
        constraints: const BoxConstraints(minHeight: 330, maxWidth: 620),
        decoration: BoxDecoration(
          color: look.elevated,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: look.divider),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          spacing: 16,
          children: [
            Icon(icon, size: 46, color: onRetry == null ? look.accent : look.secondary),
            if (onRetry == null) CircularProgressIndicator(color: look.accent),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
            ),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, color: look.secondary),
            ),
            if (onRetry case final retry?)
              IntrinsicWidth(
                child: _MainButton(icon: Icons.refresh, title: 'Повторить', onTap: retry),
              ),
          ],
        ),
      ),
    );
  }
}
