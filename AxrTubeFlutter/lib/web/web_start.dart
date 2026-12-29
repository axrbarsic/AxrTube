import 'package:flutter/material.dart';

import '../look/dialogs.dart';
import '../look/look.dart';
import '../look/press.dart';
import 'web_address.dart';
import 'web_memory.dart';

/// Начальная страница браузера: где остановились и закладки.
class WebStart extends StatelessWidget {
  const WebStart({required this.memory, required this.onOpen, required this.onResume, super.key});

  final WebMemory memory;
  final ValueChanged<String> onOpen;
  final VoidCallback onResume;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), last = memory.last, marks = memory.marks;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        if (last != null) ...[
          _title(look, 'Продолжить'),
          _Site(mark: last, icon: Icons.history, onTap: onResume),
          const SizedBox(height: 20),
        ],
        _title(look, 'Закладки'),
        for (final mark in marks)
          _Site(mark: mark, onTap: () => onOpen(mark.url), onRemove: () => _remove(context, mark)),
        const SizedBox(height: 12),
        Text(
          'Откройте сайт и нажмите звёздочку: он появится здесь. Входы на сайты браузер помнит сам. '
          'Нажали на странице magnet или .torrent — фильм сразу откроется в плеере.',
          style: TextStyle(fontSize: 14, height: 1.35, color: look.secondary),
        ),
      ],
    );
  }

  Future<void> _remove(BuildContext context, WebMark mark) async {
    final isSure = await askBelow(context, title: mark.title, choices: [('Убрать закладку', true)]);
    if (isSure ?? false) memory.unmark(mark.url);
  }

  static Widget _title(Look look, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: look.primary),
    ),
  );
}

class _Site extends StatelessWidget {
  const _Site({required this.mark, required this.onTap, this.onRemove, this.icon});

  final WebMark mark;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  /// Без значка — первая буква сайта в цветном кружке.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), site = WebAddress.site(mark.url);
    final letter = look.isMatrix ? look.primary : Colors.white;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Press(
        onTap: onTap,
        onLongPress: onRemove,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
          decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(16)),
          child: Row(
            spacing: 12,
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: look.isMatrix ? look.divider : Look.avatar(site),
                ),
                child: icon == null
                    ? Text(
                        site.isEmpty ? '?' : site[0].toUpperCase(),
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: letter),
                      )
                    : Icon(icon, size: 21, color: letter),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      mark.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: look.primary),
                    ),
                    Text(
                      site,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: look.secondary),
                    ),
                  ],
                ),
              ),
              if (onRemove != null)
                IconPress(Icons.close, label: 'Убрать закладку', color: look.secondary, size: 18, onTap: onRemove)
              else
                const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}
