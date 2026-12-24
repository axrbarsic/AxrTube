import 'package:flutter/material.dart';

import '../account/sign_in_screen.dart';
import '../app/services.dart';
import '../feed/feed_view.dart';
import '../feed/paged_feed.dart';

/// Вкладка «Вы»: аккаунт, личные списки и настройки.
class YouScreen extends StatefulWidget {
  const YouScreen({super.key});

  @override
  State<YouScreen> createState() => _YouScreenState();
}

class _YouScreenState extends State<YouScreen> {
  void _open(String title, LoadPage load) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: FeedView(load: load),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final services = Scope.of(context), account = services.account, feeds = services.feeds;
    return Scaffold(
      appBar: AppBar(title: const Text('Вы')),
      body: ListenableBuilder(
        listenable: account,
        builder: (context, _) => ListView(
          children: [
            if (account.isSignedIn) ...[
              ListTile(
                leading: const Icon(Icons.history),
                title: const Text('История'),
                onTap: () => _open('История', feeds.history),
              ),
              ListTile(
                leading: const Icon(Icons.watch_later_outlined),
                title: const Text('Смотреть позже'),
                onTap: () => _open('Смотреть позже', feeds.watchLater),
              ),
              ListTile(
                leading: const Icon(Icons.logout),
                title: const Text('Выйти из аккаунта'),
                onTap: () => _askToSignOut(context),
              ),
            ] else
              ListTile(
                leading: const Icon(Icons.login),
                title: const Text('Войти в аккаунт'),
                subtitle: const Text('Появятся рекомендации, подписки и история'),
                onTap: () => openSignIn(context),
              ),
            const Divider(),
            SwitchListTile(
              secondary: const Icon(Icons.wifi),
              title: const Text('Качать новинки подписок'),
              subtitle: const Text('Только звук и только по безлимитному Wi-Fi, если свободно больше 5 ГБ'),
              value: services.fresh.isOn,
              onChanged: (isOn) => setState(() => services.fresh.isOn = isOn),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.speed),
              title: const Text('Счётчик кадров в плеере'),
              value: services.memory['frames'] == true,
              onChanged: (isOn) => setState(() => services.memory['frames'] = isOn),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _askToSignOut(BuildContext context) async {
    final account = Scope.of(context).account;
    final isSure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Выйти из аккаунта?'),
        content: const Text('Скачанное и настройки останутся на телефоне.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Отмена')),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Выйти')),
        ],
      ),
    );
    if (isSure ?? false) await account.signOut();
  }
}
