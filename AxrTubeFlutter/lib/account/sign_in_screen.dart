import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/services.dart';
import '../look/look.dart';
import '../look/touch.dart';
import 'account.dart';

void openSignIn(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(builder: (_) => const SignInScreen()));

/// Показывает код и ждёт, пока человек введёт его на сайте Google. Пароль приложение не видит.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  late final Account _account = Scope.of(context).account;
  bool _isStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isStarted) return;
    _isStarted = true;
    // Первый кадр уже рисуется, менять состояние можно только после него.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _account.addListener(_changed);
      unawaited(_account.signIn());
    });
  }

  void _changed() {
    if (!mounted || !_account.isSignedIn || _account.code != null || _account.isStarting) return;
    Touch.success();
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _account.removeListener(_changed);
    // Экран уже разбирают: оповещать остальных можно только после кадра.
    scheduleMicrotask(_account.cancelSignIn);
    super.dispose();
  }

  Future<void> _openPage(Uri page, String code) async {
    final device = Scope.of(context).device;
    await Clipboard.setData(ClipboardData(text: code));
    await device.openPage(page);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Вход в аккаунт')),
    body: ListenableBuilder(
      listenable: _account,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 20,
          children: [
            if (_account.code case final code?) ...[
              Text(
                'Откройте ${code.page.host}${code.page.path} и введите код',
                textAlign: TextAlign.center,
                style: TextStyle(color: Look.of(context).secondary),
              ),
              SelectableText(
                code.user,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 36, fontWeight: FontWeight.bold, letterSpacing: 2),
              ),
              FilledButton(
                onPressed: () => _openPage(code.page, code.user),
                child: const Text('Скопировать код и открыть сайт'),
              ),
              Text(
                'После подтверждения этот экран закроется сам',
                textAlign: TextAlign.center,
                style: TextStyle(color: Look.of(context).secondary),
              ),
            ] else if (_account.problem case final problem?) ...[
              Text(problem, textAlign: TextAlign.center),
              FilledButton(onPressed: _account.signIn, child: const Text('Получить новый код')),
            ] else
              const Center(child: CircularProgressIndicator()),
          ],
        ),
      ),
    ),
  );
}
