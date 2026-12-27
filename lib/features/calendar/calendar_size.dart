import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../shell/app_frame.dart';

/// The sizes the calendar can have, in percent.
const calendarSizes = [75, 100, 125, 150, 200];

/// How large the calendar is drawn on this device, one of [calendarSizes]. It
/// is not synced, since it depends on the screen.
final calendarSizeProvider = NotifierProvider<CalendarSize, int>(
  CalendarSize.new,
);

class CalendarSize extends Notifier<int> {
  static const _key = 'calendar_size';

  @override
  int build() {
    final stored = int.tryParse(
      ref.watch(storeProvider).deviceValue(_key) ?? '',
    );
    return calendarSizes.contains(stored) ? stored! : 100;
  }

  bool get canGrow => state != calendarSizes.last;
  bool get canShrink => state != calendarSizes.first;

  void grow() => _set(calendarSizes.firstWhere((s) => s > state));
  void shrink() => _set(calendarSizes.lastWhere((s) => s < state));

  void _set(int size) {
    ref.read(storeProvider).setDeviceValue(_key, size == 100 ? null : '$size');
    state = size;
  }
}

/// Scales the text of the calendar in [child]. The text grows less than the
/// days, whose width stays the same. The days read the size for their height.
class CalendarScale extends ConsumerWidget {
  const CalendarScale({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        textScaler: MultipliedScaler(
          media.textScaler,
          sqrt(ref.watch(calendarSizeProvider) / 100),
        ),
      ),
      child: child,
    );
  }
}
