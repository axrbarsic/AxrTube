import 'package:flutter/material.dart';

import '../app/services.dart';
import '../feed/wording.dart';
import '../look/look.dart';
import '../look/press.dart';
import 'room_use.dart';

/// Следит за местом, пока виден на экране.
class RoomWatch extends StatefulWidget {
  const RoomWatch({required this.builder, super.key});

  final Widget Function(BuildContext context, RoomUse use) builder;

  @override
  State<RoomWatch> createState() => _RoomWatchState();
}

class _RoomWatchState extends State<RoomWatch> {
  late final _use = RoomUse(Scope.of(context));

  /// На соседней вкладке и под другой страницей мерить незачем.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _use.watch(isSeen: TickerMode.valuesOf(context).enabled && (ModalRoute.isCurrentOf(context) ?? true));
  }

  @override
  void dispose() {
    _use.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _use, builder: (context, _) => widget.builder(context, _use));
}

/// Полоса: чем занято место, цветными долями.
class RoomBar extends StatelessWidget {
  const RoomBar(this.use, {super.key});

  final RoomUse use;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(5),
    child: SizedBox(
      height: 10,
      child: ColoredBox(
        color: Look.of(context).track,
        child: Row(
          spacing: 1.5,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final MapEntry(key: part, value: size) in use.parts.entries)
              // Совсем тонкую долю глаз не увидит.
              if (size > use.total / 200)
                Expanded(
                  flex: size >> 10,
                  child: ColoredBox(color: part.color),
                ),
          ],
        ),
      ),
    ),
  );
}

/// Строка под полосой: цвет, название, сколько.
class RoomLine extends StatelessWidget {
  const RoomLine(this.part, this.size, {super.key});

  final RoomPart part;
  final int size;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return SizedBox(
      height: 26,
      child: Row(
        spacing: 8,
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: part.color, shape: BoxShape.circle),
          ),
          Expanded(
            child: Text(
              part.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: look.secondary),
            ),
          ),
          Text(Wording.bytes(size), style: TextStyle(fontSize: 14, color: look.primary)),
        ],
      ),
    );
  }
}

/// На вкладке «AXR»: сколько места занял AxrTube, чем и сколько ещё свободно.
class RoomCard extends StatelessWidget {
  const RoomCard({required this.onTap, super.key});

  /// Мельче этого в карточке не показываем: подробности на своей странице.
  static const _least = 50000000;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return RoomWatch(
      builder: (context, use) => Press(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(14)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Text(
                      use.parts.isEmpty ? 'Считаю место…' : 'AxrTube занял ${Wording.bytes(use.total)}',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: look.primary),
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 20, color: look.secondary),
                ],
              ),
              const SizedBox(height: 10),
              RoomBar(use),
              const SizedBox(height: 8),
              for (final MapEntry(key: part, value: size) in use.parts.entries)
                if (size >= _least) RoomLine(part, size),
              const SizedBox(height: 4),
              Text(
                use.parts.isEmpty ? ' ' : 'Свободно на телефоне: ${Wording.bytes(use.free)}',
                style: TextStyle(fontSize: 13, color: look.secondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
