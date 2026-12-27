import 'dart:async';

import 'package:flutter/material.dart';

import '../account/sign_in_screen.dart';
import '../app/services.dart';
import '../look/qr_code.dart';
import 'axr_mark.dart';
import 'axr_signal.dart';

/// Пустой экран телевизора: сначала вход, потом ожидание телефона.
class TvWelcome extends StatefulWidget {
  const TvWelcome({required this.services, super.key});

  final Services services;

  @override
  State<TvWelcome> createState() => _TvWelcomeState();
}

class _TvWelcomeState extends State<TvWelcome> {
  @override
  void initState() {
    super.initState();
    final account = widget.services.account;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!account.isSignedIn && account.code == null && !account.isStarting) unawaited(account.signIn());
    });
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.services.account, profile = widget.services.profile;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 56, vertical: 32),
      // Отсвет знака на чёрном: по нему экран узнаётся издалека.
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(-0.5, 0.1),
          radius: 0.9,
          colors: [Color(0xFF3A0610), Color(0xFF000000)],
        ),
      ),
      child: ListenableBuilder(
        listenable: Listenable.merge([account, profile]),
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const AxrTitle(),
            Expanded(
              child: Center(child: account.isSignedIn ? _ready(isKnown: profile.key != null) : _signIn()),
            ),
          ],
        ),
      ),
    );
  }

  Widget _ready({required bool isKnown}) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    spacing: 56,
    children: [
      const AxrSignal(),
      Flexible(
        child: isKnown
            ? const _Line(
                'Готов показывать',
                'Откройте AxrTube на телефоне рядом с телевизором, включите Bluetooth и нажмите такой значок:',
                mark: true,
              )
            : const _Line('Узнаю аккаунт…', 'Если надпись не меняется, проверьте сеть и нажмите OK на пульте.'),
      ),
    ],
  );

  Widget _signIn() {
    final account = widget.services.account;
    if (account.code case final code?) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 48,
        children: [
          QrView('${code.page}'),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                const _Line('Войдите в тот же аккаунт, что на телефоне', 'Наведите камеру на код или введите его на'),
                Text('${code.page.host}${code.page.path}', style: const TextStyle(fontSize: 20, color: Colors.white)),
                Text(
                  code.user,
                  style: const TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 3,
                    color: Colors.white,
                  ),
                ),
                CodeLifetime(expires: code.expires),
              ],
            ),
          ),
        ],
      );
    }
    if (account.problem case final problem?) return _Line(problem, 'Нажмите OK на пульте, чтобы получить новый код.');
    return const CircularProgressIndicator(color: Colors.white);
  }
}

class _Line extends StatelessWidget {
  const _Line(this.title, this.details, {this.mark = false});

  final String title, details;

  /// Показать знак, который надо искать на телефоне.
  final bool mark;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 8,
    children: [
      Text(
        title,
        style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600, color: Colors.white),
      ),
      Text(details, style: const TextStyle(fontSize: 18, color: Colors.white70)),
      if (mark)
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: AxrMark(color: Colors.white, height: 44),
        ),
    ],
  );
}
