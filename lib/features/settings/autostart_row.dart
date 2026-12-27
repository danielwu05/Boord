import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../platform/autostart.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';

final autostartProvider = Provider<Autostart>((ref) => systemAutostart());

/// Whether borrd opens when the computer starts. Nothing where that cannot be.
class AutostartRow extends ConsumerStatefulWidget {
  const AutostartRow({super.key});

  @override
  ConsumerState<AutostartRow> createState() => _AutostartRowState();
}

class _AutostartRowState extends ConsumerState<AutostartRow> {
  late final _autostart = ref.read(autostartProvider);
  late bool _on = _read();
  String? _problem;

  bool _read() {
    try {
      return _autostart.isSupported && _autostart.isOn;
    } catch (_) {
      return false;
    }
  }

  void _change(bool on) {
    String? problem;
    try {
      _autostart.set(on);
    } catch (error) {
      problem = 'This could not be changed. $error';
    }
    setState(() {
      _on = _read();
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_autostart.isSupported) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CheckRow(
          value: _on,
          text: 'Open borrd when the computer starts',
          sub: 'As soon as you log in. Only on this computer',
          onChanged: _change,
        ),
        if (_problem case final problem?)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Semantics(
              liveRegion: true,
              child: Text(
                problem,
                style: body(context, weight: FontWeight.w700),
              ),
            ),
          ),
        const SizedBox(height: 10),
      ],
    );
  }
}
