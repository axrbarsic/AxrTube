import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../look/capsule.dart';
import '../look/look.dart';
import '../look/pictures.dart';
import '../look/touch.dart';
import 'channel.dart';

/// Шапка канала: картинка, имя, подписчики, описание и кнопка подписки во всю ширину.
class ChannelHeader extends StatefulWidget {
  const ChannelHeader({required this.channel, this.video, super.key});

  final Channel channel;

  /// Любой ролик канала: о подписке YouTube сообщает в ответе о ролике.
  final String? video;

  @override
  State<ChannelHeader> createState() => _ChannelHeaderState();
}

class _ChannelHeaderState extends State<ChannelHeader> {
  late final Services _services = Scope.of(context);
  bool _isBusy = false;
  String? _problem;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_services.followed.isLoaded) unawaited(_services.followed.open());
    unawaited(_ask());
  }

  @override
  void didUpdateWidget(ChannelHeader old) {
    super.didUpdateWidget(old);
    if (old.video != widget.video || old.channel.id != widget.channel.id) unawaited(_ask());
  }

  Future<void> _ask() async {
    if (widget.video case final video?) await _services.followed.ask(widget.channel.id, video);
  }

  Future<void> _toggle() async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _problem = null;
    });
    String? problem;
    final isOn = _services.followed.contains(widget.channel.id);
    try {
      if (isOn == null) {
        await (widget.video == null ? _services.followed.refresh() : _ask());
        if (_services.followed.contains(widget.channel.id) == null) problem = 'Не удалось узнать о подписке';
      } else {
        await _services.followed.setFollowed(widget.channel, isOn: !isOn);
      }
    } on Exception {
      problem = 'Не удалось изменить подписку';
    }
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
    final channel = widget.channel, small = TextStyle(fontSize: 13, color: Look.of(context).secondary);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Row(
            spacing: 14,
            children: [
              Avatar(title: channel.title, size: 72, link: channel.picture),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      channel.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 22, height: 1.15, fontWeight: FontWeight.bold),
                    ),
                    if (channel.about case final about?) Text(about, style: small),
                  ],
                ),
              ),
            ],
          ),
          if (channel.description case final text? when text.isNotEmpty)
            Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: small),
          ListenableBuilder(
            listenable: _services.followed,
            builder: (_, _) => SubscribeButton(
              isOn: _services.followed.contains(channel.id),
              isWide: true,
              onTap: _isBusy ? null : _toggle,
            ),
          ),
          if (_problem case final problem?) Text(problem, style: small),
        ],
      ),
    );
  }
}

/// Вкладки канала с подчёркиванием.
class ChannelTabs extends StatelessWidget {
  const ChannelTabs({required this.isShorts, required this.onSelect, super.key});

  final bool isShorts;
  final ValueChanged<bool> onSelect;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    Widget tab(String title, {required bool isOn, required bool value}) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        Touch.choice();
        onSelect(value);
      },
      child: Container(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(width: 2, color: isOn ? look.primary : Colors.transparent)),
        ),
        child: Text(
          title,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: isOn ? look.primary : look.secondary),
        ),
      ),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(width: 0.5, color: look.divider)),
      ),
      child: Row(
        spacing: 24,
        children: [
          tab('Видео', isOn: !isShorts, value: false),
          tab('Shorts', isOn: isShorts, value: true),
        ],
      ),
    );
  }
}
