import 'package:flutter/widgets.dart';

/// Следит за большим источником, но перестраивается, только когда меняется выбранное из него.
/// Выбирают записью `(a, b)`: записи сравниваются по содержимому.
class Picked<T> extends StatefulWidget {
  const Picked({required this.source, required this.pick, required this.builder, super.key});

  final Listenable source;
  final T Function() pick;
  final Widget Function(BuildContext context, T picked) builder;

  @override
  State<Picked<T>> createState() => _PickedState<T>();
}

class _PickedState<T> extends State<Picked<T>> {
  late T _picked;

  @override
  void initState() {
    super.initState();
    widget.source.addListener(_check);
  }

  @override
  void didUpdateWidget(Picked<T> old) {
    super.didUpdateWidget(old);
    old.source.removeListener(_check);
    widget.source.addListener(_check);
  }

  @override
  void dispose() {
    widget.source.removeListener(_check);
    super.dispose();
  }

  void _check() {
    if (widget.pick() != _picked) setState(() {});
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _picked = widget.pick());
}
