import 'package:flutter/material.dart';

import '../app/services.dart';
import '../look/look.dart';

/// Серая заготовка карточки, пока грузится первая страница.
class CardSkeleton extends StatefulWidget {
  const CardSkeleton({super.key});

  @override
  State<CardSkeleton> createState() => _CardSkeletonState();
}

class _CardSkeletonState extends State<CardSkeleton> with SingleTickerProviderStateMixin {
  late final _breath = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final _opacity = Tween(begin: 1.0, end: 0.55).animate(CurvedAnimation(parent: _breath, curve: Curves.easeInOut));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.disableAnimationsOf(context) ? _breath.stop() : _breath.repeat(reverse: true);
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  Widget _box(Color color, double? width, double height) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
  );

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), color = look.placeholder;
    final isCombat = Scope.of(context).settings.combatMode;
    return ExcludeSemantics(
      child: FadeTransition(
        opacity: _opacity,
        child: isCombat
            ? Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: look.divider)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [_box(color, null, 18), _box(color, 160, 18), _box(color, 220, 12)],
                ),
              )
            : Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Column(
                  spacing: 10,
                  children: [
                    AspectRatio(
                      aspectRatio: 16 / 9,
                      child: ColoredBox(color: color),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 12,
                        children: [
                          CircleAvatar(radius: 18, backgroundColor: color),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: 6,
                              children: [_box(color, null, 14), _box(color, 180, 12)],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
