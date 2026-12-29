import 'dart:async';

import 'package:flutter/material.dart';

import '../app/services.dart';
import '../settings/rows.dart';

/// Сторож торрентов: включён ли VPN прямо сейчас и пускать ли торренты без него.
class VpnRow extends StatefulWidget {
  const VpnRow({super.key});

  @override
  State<VpnRow> createState() => _VpnRowState();
}

class _VpnRowState extends State<VpnRow> {
  static const _every = Duration(seconds: 2);

  late final _services = Scope.of(context);
  Timer? _timer;
  bool? _isOn;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_every, (_) => unawaited(_look()));
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_look()));
  }

  Future<void> _look() async {
    if (!mounted) return;
    final isOn = await _services.device.tunnel().catchError((_) => null) != null;
    if (mounted && isOn != _isOn) setState(() => _isOn = isOn);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _services.settings,
    builder: (_, _) {
      final needsVpn = _services.settings.torrentsNeedVpn;
      return SwitchRow(
        title: 'Торренты только через VPN',
        note: switch (_isOn) {
          null => 'Проверяю VPN…',
          true => 'VPN включён, провайдер торрентов не видит',
          false when needsVpn => 'VPN выключен, торренты стоят',
          false => 'VPN выключен, провайдер видит торренты',
        },
        value: needsVpn,
        onChanged: (isOn) => _services.settings.torrentsNeedVpn = isOn,
      );
    },
  );
}
