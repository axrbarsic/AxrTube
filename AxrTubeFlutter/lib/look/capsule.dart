import 'package:flutter/material.dart';

import 'look.dart';
import 'press.dart';
import 'touch.dart';
import 'touch_room.dart';

/// Кнопка подписки. Пока состояние неизвестно, она ничего не утверждает.
class SubscribeButton extends StatelessWidget {
  const SubscribeButton({required this.isOn, required this.onTap, this.isWide = false, super.key});

  final bool? isOn;
  final VoidCallback? onTap;
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context), isCall = isOn == false;
    final title = switch (isOn) {
      null => 'Подписка',
      true => 'Вы подписаны',
      false => 'Подписаться',
    };
    return TouchRoom(
      child: Press(
        touch: Touch.act,
        onTap: onTap,
        child: Container(
          height: 36,
          width: isWide ? double.infinity : null,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: isCall ? look.chipSelected : look.chip,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Center(
            widthFactor: isWide ? null : 1,
            child: Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: isCall ? look.chipSelectedText : look.primary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
