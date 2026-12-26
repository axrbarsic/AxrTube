import 'package:flutter/widgets.dart';

import '../core/calm.dart';

/// Замечает прокрутку любого списка внутри себя. Движение, начатое не пальцем, не считается:
/// стенограмма, например, едет сама всё время, пока играет ролик.
class CalmScroll extends StatefulWidget {
  const CalmScroll({required this.calm, required this.child, super.key});

  final Calm calm;
  final Widget child;

  @override
  State<CalmScroll> createState() => _CalmScrollState();
}

class _CalmScrollState extends State<CalmScroll> {
  bool _isByHand = false;

  bool _moved(ScrollNotification news) {
    switch (news) {
      case ScrollStartNotification(:final dragDetails):
        _isByHand = dragDetails != null;
      case ScrollUpdateNotification(:final dragDetails?):
        _isByHand = dragDetails.delta != Offset.zero || _isByHand;
      case ScrollEndNotification():
        _isByHand = false;
      default:
    }
    // После броска список катится уже без пальца, но это та же прокрутка.
    if (_isByHand) widget.calm.touch();
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(onNotification: _moved, child: widget.child);
}
