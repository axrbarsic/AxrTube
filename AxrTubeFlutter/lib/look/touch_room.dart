import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Мелкая кнопка: на вид прежняя, а нажать можно и чуть мимо. Работает внутри [TouchRooms].
class TouchRoom extends SingleChildRenderObjectWidget {
  const TouchRoom({required super.child, super.key});

  @override
  RenderObject createRenderObject(BuildContext context) => RenderTouchRoom();
}

class RenderTouchRoom extends RenderProxyBox {
  /// Столько места нужно пальцу.
  static const _finger = 44.0;

  Rect get _touch => Rect.fromCenter(
    center: size.center(Offset.zero),
    width: size.width < _finger ? _finger : size.width,
    height: size.height < _finger ? _finger : size.height,
  );

  RenderTouchRooms? _home;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    RenderObject? above = parent;
    while (above != null && above is! RenderTouchRooms) {
      above = above.parent;
    }
    _home = (above as RenderTouchRooms?)?.._rooms.add(this);
  }

  @override
  void detach() {
    _home?._rooms.remove(this);
    _home = null;
    super.detach();
  }
}

/// Область, внутри которой промах рядом с мелкой кнопкой достаётся ей, а не тому, что под пальцем.
class TouchRooms extends SingleChildRenderObjectWidget {
  const TouchRooms({required super.child, super.key});

  @override
  RenderObject createRenderObject(BuildContext context) => RenderTouchRooms();
}

class RenderTouchRooms extends RenderProxyBox {
  final _rooms = <RenderTouchRoom>{};

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    ({RenderTouchRoom room, Offset place, double miss})? near;
    for (final room in _rooms) {
      if (!room.hasSize) continue;
      final shift = MatrixUtils.getAsTranslation(room.getTransformTo(this));
      // Повёрнутую или сжатую кнопку не трогаем: её найдёт обычный поиск.
      if (shift == null) continue;
      final place = position - shift;
      if (!room._touch.contains(place)) continue;
      final inside = Offset(place.dx.clamp(0, room.size.width - 0.01), place.dy.clamp(0, room.size.height - 0.01));
      final miss = (place - inside).distance;
      if (near == null || miss < near.miss) near = (room: room, place: inside, miss: miss);
    }
    if (near case (:final room, :final place, miss: _)) {
      final isHit = result.addWithPaintOffset(
        offset: position - place,
        position: position,
        hitTest: (result, _) => room.hitTest(result, position: place),
      );
      if (isHit) return true;
    }
    return super.hitTestChildren(result, position: position);
  }
}
