import 'package:flutter/material.dart';

import '../look/look.dart';
import '../look/press.dart';
import 'parcel.dart';

/// Посылка в списке. Высота постоянная: строка не прыгает, что бы в ней ни менялось.
class ParcelRow extends StatelessWidget {
  const ParcelRow(
    this.parcel, {
    required this.speed,
    required this.onShow,
    required this.onRetry,
    required this.onForget,
    super.key,
  });

  final Parcel parcel;
  final int speed;
  final VoidCallback onShow, onRetry, onForget;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), stage = parcel.stage, isDone = stage == ParcelStage.done;
    return SizedBox(
      height: 88,
      child: Row(
        spacing: 12,
        children: [
          Icon(
            switch (stage) {
              ParcelStage.done => Icons.check_circle_outline,
              ParcelStage.stuck => Icons.error_outline,
              _ => parcel.isMine ? Icons.arrow_circle_up_outlined : Icons.arrow_circle_down_outlined,
            },
            size: 28,
            color: look.primary,
          ),
          Expanded(
            child: Press(
              squeezes: false,
              label: parcel.title,
              onTap: isDone && !parcel.isMine ? onShow : null,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 3,
                children: [
                  Text(
                    parcel.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: look.primary),
                  ),
                  Text(
                    parcel.words(speed),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: look.secondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  SizedBox(
                    height: 4,
                    width: double.infinity,
                    child: isDone
                        ? null
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: ColoredBox(
                              color: look.track,
                              child: FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: parcel.part,
                                child: const ColoredBox(color: Look.cached),
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
          if (stage == ParcelStage.stuck && parcel.isMine)
            IconPress(Icons.refresh, label: 'Повторить', color: look.primary, size: 24, onTap: onRetry),
          if (isDone && !parcel.isMine)
            IconPress(Icons.folder_open, label: 'Показать', color: look.primary, size: 24, onTap: onShow),
          IconPress(
            Icons.close,
            label: isDone ? 'Убрать из списка' : 'Отменить',
            color: look.secondary,
            size: 22,
            onTap: onForget,
          ),
        ],
      ),
    );
  }
}
