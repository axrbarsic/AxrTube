import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/services.dart';
import '../look/look.dart';
import '../look/qr_code.dart';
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
  late final _life = AppLifecycleListener(onResume: _account.returned);
  bool _isStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isStarted) return;
    _isStarted = true;
    _life;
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
    _life.dispose();
    _account.removeListener(_changed);
    // Экран уже разбирают: оповещать остальных можно только после кадра.
    scheduleMicrotask(_account.cancelSignIn);
    super.dispose();
  }

  Future<void> _openPage(Uri page) => Scope.of(context).device.openPage(page);

  Future<void> _copy(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    Touch.success();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Вход в аккаунт')),
    body: ListenableBuilder(
      listenable: _account,
      builder: (context, _) => SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 22,
          children: [
            if (_account.code case final code?) ...[
              const Text(
                'Откройте страницу Google и подтвердите вход. Код уже будет вписан.',
                textAlign: TextAlign.center,
              ),
              FilledButton(onPressed: () => _openPage(code.page), child: const Text('Открыть страницу Google')),
              const Divider(height: 1),
              Text(
                'Или подтвердите на другом устройстве',
                textAlign: TextAlign.center,
                style: TextStyle(color: Look.of(context).secondary),
              ),
              Center(child: QrView('${code.page}')),
              Center(
                child: OutlinedButton.icon(
                  onPressed: () => _copy(code.user),
                  icon: const Icon(Icons.copy),
                  label: Text(code.user, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
                ),
              ),
              CodeLifetime(expires: code.expires),
            ] else if (_account.problem case final problem?) ...[
              Text(problem, textAlign: TextAlign.center),
              FilledButton(onPressed: _account.signIn, child: const Text('Получить новый код')),
            ] else
              const Padding(
                padding: EdgeInsets.only(top: 80),
                child: Center(child: CircularProgressIndicator()),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Сколько ещё действует код.
class CodeLifetime extends StatefulWidget {
  const CodeLifetime({super.key, required this.expires});

  final DateTime expires;

  @override
  State<CodeLifetime> createState() => _CodeLifetimeState();
}

class _CodeLifetimeState extends State<CodeLifetime> {
  late final _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _tick;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.expires.difference(DateTime.now()), seconds = left.isNegative ? 0 : left.inSeconds;
    return Text(
      'Ждём подтверждения. Код действует ещё ${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')}',
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 13, color: Look.of(context).secondary),
    );
  }
}
