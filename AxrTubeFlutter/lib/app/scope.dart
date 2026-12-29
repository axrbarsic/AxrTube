import 'package:flutter/widgets.dart';

import 'services.dart';

/// Раздаёт [Services] экранам.
class Scope extends InheritedWidget {
  const Scope({required this.services, required super.child, super.key});

  final Services services;

  static Services of(BuildContext context) => context.getInheritedWidgetOfExactType<Scope>()!.services;

  @override
  bool updateShouldNotify(Scope old) => old.services != services;
}
