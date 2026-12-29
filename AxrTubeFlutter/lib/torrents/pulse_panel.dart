import 'dart:async';

import 'package:flutter/material.dart';

import '../feed/wording.dart';
import '../look/look.dart';
import '../player/combat_readouts.dart';
import '../player/playback.dart';
import '../player/traffic.dart';
import 'film_pulse.dart';
import 'piece_map.dart';
import 'pulse_watch.dart';
import 'pulse_words.dart';

/// Живая панель под фильмом из раздачи: что происходит, с какой скоростью, от скольких людей и какие куски уже здесь.
/// Высота от слов не зависит: иначе всё, что ниже, прыгало бы вверх и вниз.
class PulsePanel extends StatefulWidget {
  const PulsePanel({required this.watch, required this.playback, super.key});

  final PulseWatch watch;
  final Playback playback;

  @override
  State<PulsePanel> createState() => _PulsePanelState();
}

class _PulsePanelState extends State<PulsePanel> {
  /// Место, над которым палец: доля фильма.
  double? _aim;

  Duration _time(double part) => widget.playback.length * part;

  @override
  Widget build(BuildContext context) {
    final watch = widget.watch, look = Look.of(context);
    return ListenableBuilder(
      listenable: watch,
      builder: (context, _) {
        final pulse = watch.pulse, isWaiting = watch.isWaiting, hasMap = pulse != null && pulse.have.isNotEmpty;
        final small = TextStyle(fontSize: 13, color: look.secondary);
        return Container(
          margin: const EdgeInsets.only(top: 16),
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
                      PulseWords.now(
                        pulse,
                        isWaiting: isWaiting,
                        speed: watch.speed,
                        supply: watch.supply,
                        isFar: watch.isFar,
                        problem: watch.isFar ? null : watch.problem,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: look.primary),
                    ),
                  ),
                  if (isWaiting) Text('жду ${PulseWords.time(watch.waited)}', style: small),
                ],
              ),
              _Wanted(isWaiting ? pulse?.wanted?.part : null),
              Row(
                children: [
                  _Figure('${Traffic.bytes(watch.speed)}/с', 'скорость', flex: 6),
                  _Figure(
                    '${pulse?.peers ?? 0}',
                    Wording.plural(pulse?.peers ?? 0, 'раздающий', 'раздающих', 'раздающих'),
                  ),
                  if (hasMap)
                    _Figure(PulseWords.time(watch.supply), 'запас вперёд')
                  else
                    _Figure('${((pulse?.part ?? 0) * 100).floor()}%', 'фильма здесь'),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 40,
                child: SpeedCurve(traffic: watch.traffic, isMoving: !watch.traffic.isQuiet(DateTime.now())),
              ),
              if (hasMap) ..._map(pulse, small),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _map(FilmPulse pulse, TextStyle small) => [
    const SizedBox(height: 14),
    PieceMap(
      pulse: pulse,
      arrived: widget.watch.arrived,
      onAim: (part) => setState(() => _aim = part),
      onLeap: (part) => unawaited(widget.playback.leap(_time(part))),
    ),
    const SizedBox(height: 8),
    Stack(
      children: [
        // Под пальцем подсказка меняется, но место держит прежнее.
        Visibility.maintain(
          visible: _aim == null,
          child: Text(
            'Синее уже скачано, красная рамка — где вы. Нажмите на клетку, чтобы перейти туда.',
            style: small,
          ),
        ),
        if (_aim case final aim?) Text('Отпустите: перейду на ${Wording.clock(_time(aim))}', maxLines: 1, style: small),
      ],
    ),
  ];
}

/// Насколько пришёл кусок, без которого картинки не будет.
class _Wanted extends StatelessWidget {
  const _Wanted(this.part);

  final double? part;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 22,
    child: part == null
        ? null
        : Center(
            child: TweenAnimationBuilder(
              tween: Tween<double>(end: part),
              duration: const Duration(milliseconds: 500),
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 5,
                borderRadius: BorderRadius.circular(3),
                color: Look.cached,
                backgroundColor: Look.of(context).track,
              ),
            ),
          ),
  );
}

/// Крупное число и что оно значит.
class _Figure extends StatelessWidget {
  const _Figure(this.value, this.name, {this.flex = 5});

  final String value, name;
  final int flex;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Expanded(
      flex: flex,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 1,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: look.primary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(name, maxLines: 1, style: TextStyle(fontSize: 12, color: look.secondary)),
        ],
      ),
    );
  }
}
