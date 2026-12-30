import 'package:flutter/material.dart';

import '../look/look.dart';
import '../look/press.dart';

/// Страница не открылась: почему и что с этим делать.
class WebTrouble extends StatelessWidget {
  const WebTrouble(this.text, {required this.onRetry, super.key});

  final String text;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 18,
          children: [
            Icon(Icons.cloud_off, size: 44, color: look.secondary),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 16, height: 1.35, color: look.primary),
            ),
            Press(
              onTap: onRetry,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                decoration: BoxDecoration(color: look.chip, borderRadius: BorderRadius.circular(20)),
                child: Text(
                  'Попробовать ещё раз',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: look.primary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
