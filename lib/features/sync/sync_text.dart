import '../../core/day.dart';
import '../../data/settings.dart';
import '../../shell/format.dart';
import '../review/when.dart' show count;
import 'sync_state.dart';

/// How syncing is going, in a few words.
String syncStatus(SyncState sync, Settings settings, DateTime now) {
  if (!sync.isOn) return 'Not set up';
  if (sync.isWorking) return 'Syncing…';
  final last = sync.lastAt;
  final when = last == null ? null : syncTime(last, settings, now);
  if (sync.problem != null) {
    final waiting = sync.waiting == 0
        ? ''
        : ' · ${count(sync.waiting, 'change')} waiting';
    return '${when == null ? 'Not synced yet' : 'Last synced $when'}$waiting';
  }
  return when == null ? 'No other device found yet' : 'Synced $when';
}

/// Such as `just now`, `at 14:05` or `Mon 4 Jan`.
String syncTime(DateTime at, Settings settings, DateTime now) {
  if (now.difference(at).abs() < const Duration(minutes: 1)) return 'just now';
  return Day.of(at) == Day.of(now)
      ? 'at ${formatTime(at, time24: settings.time24)}'
      : 'on ${formatShortDay(Day.of(at), settings.dateFormat)}';
}
