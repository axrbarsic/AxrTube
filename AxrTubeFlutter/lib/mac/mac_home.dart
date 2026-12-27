import 'dart:async';

import 'package:flutter/material.dart';

import '../account/account.dart';
import '../account/profile.dart';
import '../look/toast.dart';
import '../tv/axr_mark.dart';
import '../tv/axr_signal.dart';
import 'film_desk.dart';
import 'mac_link.dart';
import 'mac_remote.dart';
import 'torrent_list.dart';

/// Окно на Mac: бросили фильм или ссылку, и он пошёл на телевизоре.
class MacApp extends StatelessWidget {
  const MacApp({
    required this.desk,
    required this.account,
    required this.profile,
    required this.link,
    required this.openPage,
    super.key,
  });

  final FilmDesk desk;
  final Account account;
  final Profile profile;
  final MacLink link;
  final Future<void> Function(Uri page) openPage;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'AxrTube',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      colorScheme: const ColorScheme.dark(primary: AxrMark.red, onPrimary: Colors.white, surface: Color(0xFF141414)),
    ),
    home: ToastLayer(
      toasts: desk.toasts,
      child: Scaffold(
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(-0.8, -1),
              radius: 1.4,
              colors: [Color(0xFF3A0610), Colors.black],
            ),
          ),
          child: ListenableBuilder(
            listenable: Listenable.merge([desk, account, profile, desk.torrents]),
            builder: (context, _) => Column(
              children: [
                _Head(desk: desk, name: profile.key == null ? null : profile.name),
                Expanded(
                  child: account.isSignedIn
                      ? _Desk(desk: desk, link: link)
                      : _SignIn(account: account, openPage: openPage),
                ),
                if (desk.film != null) MacRemote(desk: desk),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _Head extends StatelessWidget {
  const _Head({required this.desk, required this.name});

  final FilmDesk desk;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final isNear = desk.finder.address != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 36, 24, 12),
      child: Row(
        spacing: 12,
        children: [
          AxrMark(color: Colors.white, isOn: desk.film != null, height: 34),
          const Text('AxrTube', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const Spacer(),
          if (name != null) ...[
            Icon(Icons.circle, size: 10, color: isNear ? const Color(0xFF30D158) : Colors.white30),
            Text(
              isNear ? 'Телевизор рядом' : 'Телевизор не отвечает: откройте на нём AxrTube',
              style: const TextStyle(fontSize: 14, color: Colors.white70),
            ),
          ],
        ],
      ),
    );
  }
}

/// Место для фильма и список раздач.
class _Desk extends StatefulWidget {
  const _Desk({required this.desk, required this.link});

  final FilmDesk desk;
  final MacLink link;

  @override
  State<_Desk> createState() => _DeskState();
}

class _DeskState extends State<_Desk> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    _text.clear();
    unawaited(widget.desk.take(text));
  }

  Future<void> _pick() async {
    if (await widget.link.pick() case final path?) await widget.desk.take(path);
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
    children: [
      Container(
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white24),
        ),
        child: Column(
          spacing: 16,
          children: [
            if (widget.desk.work case final work?)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 14,
                children: [
                  const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
                  Text(work, style: const TextStyle(fontSize: 18)),
                ],
              )
            else
              const Text(
                'Перетащите сюда фильм или файл .torrent',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
              ),
            Row(
              spacing: 10,
              children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    onSubmitted: (_) => _send(),
                    decoration: const InputDecoration(
                      hintText: 'Или вставьте ссылку magnet',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                FilledButton(onPressed: _send, child: const Text('Смотреть')),
                OutlinedButton(onPressed: () => unawaited(_pick()), child: const Text('Выбрать файл…')),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      TorrentList(desk: widget.desk),
    ],
  );
}

/// Аккаунт нужен, чтобы телевизор узнал своего.
class _SignIn extends StatelessWidget {
  const _SignIn({required this.account, required this.openPage});

  final Account account;
  final Future<void> Function(Uri page) openPage;

  @override
  Widget build(BuildContext context) => Center(
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 48,
      children: [
        const AxrSignal(height: 150),
        SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 14,
            children: [
              const Text(
                'Войдите в тот же аккаунт, что и на телевизоре',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
              ),
              const Text('По нему телевизор узнаёт своего. Пароль приложение не видит.'),
              if (account.code case final code?) ...[
                SelectableText(
                  code.user,
                  style: const TextStyle(fontSize: 34, fontWeight: FontWeight.bold, letterSpacing: 3),
                ),
                FilledButton(onPressed: () => openPage(code.page), child: const Text('Открыть страницу Google')),
              ] else if (account.isStarting)
                const CircularProgressIndicator()
              else ...[
                if (account.problem case final problem?) Text(problem),
                FilledButton(onPressed: () => unawaited(account.signIn()), child: const Text('Войти')),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}
