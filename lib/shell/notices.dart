import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/day.dart';
import '../data/providers.dart';
import '../data/settings.dart';
import '../platform/system_notices.dart';
import 'lock_controller.dart' show LockScope;
import 'lock_providers.dart';
import 'module.dart';
import 'nav.dart';
import 'registry.dart';

/// Quiet hours, as hours of the day.
const quietFrom = 22, quietTo = 7;

bool _wanted(NoticeKind kind, Settings s) => switch (kind) {
  NoticeKind.reviews => s.notifyReviews,
  NoticeKind.events => s.notifyEvents,
  NoticeKind.exams => s.notifyExams,
  NoticeKind.habits => s.notifyHabits,
  NoticeKind.diary => s.notifyDiary,
  NoticeKind.mail => s.notifyMail,
  NoticeKind.timer || NoticeKind.updates => true,
};

/// The reminders of a day that the user wants, by time.
final noticesOnProvider = Provider.autoDispose.family<List<Notice>, Day>((
  ref,
  day,
) {
  final settings = ref.watch(settingsProvider);
  return [
    for (final module in ref.watch(modulesProvider))
      for (final notice in module.notices(ref, day))
        if (_wanted(notice.kind, settings)) notice,
  ]..sort((a, b) => a.at.compareTo(b.at));
});

/// Until when the user does not want to see a reminder, by its id.
final hiddenNoticesProvider =
    NotifierProvider<HiddenNotices, Map<String, DateTime>>(HiddenNotices.new);

class HiddenNotices extends Notifier<Map<String, DateTime>> {
  static const _key = 'notices';

  @override
  Map<String, DateTime> build() {
    try {
      final stored = jsonDecode(
        ref.watch(storeProvider).deviceValue(_key) ?? '{}',
      );
      return {
        for (final MapEntry(:key, :value) in (stored as Map).entries)
          key as String: DateTime.parse(value as String),
      };
    } catch (_) {
      return const {};
    }
  }

  /// Hides it for [time], or for good.
  void hide(Notice notice, [Duration? time]) {
    final now = ref.read(clockProvider).now();
    state = {
      for (final MapEntry(:key, :value) in state.entries)
        if (value.isAfter(now)) key: value,
      notice.id: time == null ? notice.until : now.add(time),
    };
    try {
      ref
          .read(storeProvider)
          .setDeviceValue(
            _key,
            jsonEncode({
              for (final MapEntry(:key, :value) in state.entries)
                key: value.toUtc().toIso8601String(),
            }),
          );
    } catch (_) {
      // It may show up again after a restart.
    }
  }
}

/// The reminders to show now, the newest first.
final currentNoticesProvider = Provider<List<Notice>>((ref) {
  final now = ref.watch(clockProvider).now();
  final hidden = ref.watch(hiddenNoticesProvider);
  final isPrivate = ref.watch(privateHiddenProvider);
  final all = ref.watch(noticesOnProvider(ref.watch(todayProvider)));
  DateTime start(Notice notice) {
    final later = hidden[notice.id];
    return later != null && later.isAfter(notice.at) ? later : notice.at;
  }

  // Again when the next one starts or ends.
  Duration? next;
  for (final notice in all) {
    for (final time in [start(notice), notice.until]) {
      final wait = time.difference(now);
      if (wait > Duration.zero && (next == null || wait < next)) next = wait;
    }
  }
  if (next != null) {
    // At most some minutes, because timers stand still while a device sleeps.
    const most = Duration(minutes: 5);
    final timer = Timer(
      next < most ? next + const Duration(milliseconds: 1) : most,
      ref.invalidateSelf,
    );
    ref.onDispose(timer.cancel);
  }
  return [
    for (final notice in all.reversed)
      if (!start(notice).isAfter(now) &&
          notice.until.isAfter(now) &&
          !(isPrivate && notice.private))
        notice,
  ];
});

/// Whether this device shows reminders as notifications of the system.
final sendsNoticesProvider = NotifierProvider<SendsNotices, bool>(
  SendsNotices.new,
);

class SendsNotices extends Notifier<bool> {
  static const _key = 'system notices';

  @override
  bool build() => ref.watch(storeProvider).deviceValue(_key) == 'on';

  /// False when the system does not allow it.
  Future<bool> turn(bool on) async {
    final sender = ref.read(noticeSenderProvider);
    if (on && !await sender.allow()) return false;
    ref.read(storeProvider).setDeviceValue(_key, on ? 'on' : null);
    state = on;
    await sender.update();
    return true;
  }
}

/// Hands the reminders to the system. `BorrdApp` updates it when the app opens,
/// every few minutes, and when the user leaves.
final noticeSenderProvider = Provider<NoticeSender>(NoticeSender._);

class NoticeSender {
  NoticeSender._(this._ref);

  static const _days = 7;

  /// iOS keeps 64.
  static const _most = 60;

  final Ref _ref;
  bool _started = false;
  String _last = '';
  final _shown = <String>{};

  SystemNotices get _system => _ref.read(systemNoticesProvider);

  Future<void> _start() async {
    if (_started) return;
    _started = true;
    await _system.start((page) {
      if (!_ref.mounted) return;
      final [id, ...rest] = page.split('#');
      _ref.read(navProvider.notifier).go(id, args: rest.firstOrNull);
    });
    // What was there before the app opened is in the bell.
    _shown.addAll(_ref.read(currentNoticesProvider).map((n) => n.id));
    _ref.listen(currentNoticesProvider, (_, _) => unawaited(update()));
  }

  Future<bool> allow() async {
    try {
      await _start();
      return await _system.allow();
    } catch (_) {
      return false;
    }
  }

  /// Brings the system up to date. Never throws.
  Future<void> update() async {
    try {
      final on = _ref.read(sendsNoticesProvider);
      if (!on && !_started) return;
      await _start();
      if (!_ref.mounted) return;
      if (!_system.canSchedule) return on ? await _showNew() : null;
      // Nobody knows before when a new version comes out.
      if (on) await _showNew(only: NoticeKind.updates);
      final notices = on ? _coming() : const <SystemNotice>[];
      if (_last == '$notices') return;
      _last = '$notices';
      await _system.schedule(notices);
    } catch (_) {
      _last = ''; // Tried again the next time.
    }
  }

  Future<void> _showNew({NoticeKind? only}) async {
    for (final notice in _ref.read(currentNoticesProvider)) {
      if (only != null && notice.kind != only) continue;
      if (!_shown.add(notice.id)) continue;
      final sent = _toSystem(notice, notice.at);
      if (!_isQuiet(_ref.read(clockProvider).now())) await _system.show(sent);
    }
  }

  List<SystemNotice> _coming() {
    final now = _ref.read(clockProvider).now();
    final Day today = _ref.read(todayProvider);
    final hidden = _ref.read(hiddenNoticesProvider);
    final found = <SystemNotice>[];
    // Held for all days, so that the review forecast is made once.
    final days = [
      for (var i = 0; i < _days; i++)
        _ref.listen(noticesOnProvider(today.addDays(i)), (_, _) {}),
    ];
    try {
      for (final day in days) {
        for (final notice in day.read()) {
          final later = hidden[notice.id];
          var at = later != null && later.isAfter(notice.at)
              ? later
              : notice.at;
          if (_isQuiet(at)) {
            final local = at.toLocal();
            at = DateTime(
              local.year,
              local.month,
              local.day + (local.hour >= quietFrom ? 1 : 0),
              quietTo,
            );
          }
          // Too late once it is over, such as an event in the quiet hours.
          if (at.isAfter(now) && at.isBefore(notice.until)) {
            found.add(_toSystem(notice, at));
          }
        }
      }
    } finally {
      for (final day in days) {
        day.close();
      }
    }
    found.sort((a, b) => a.at.compareTo(b.at));
    return found.take(_most).toList();
  }

  bool _isQuiet(DateTime time) {
    final hour = time.toLocal().hour;
    return _ref.read(settingsProvider).quietHours &&
        (hour >= quietFrom || hour < quietTo);
  }

  /// With the app lock on, others who see the screen learn nothing.
  SystemNotice _toSystem(Notice notice, DateTime at) {
    final lock = _ref.read(lockProvider);
    final plain =
        !lock.loaded ||
        lock.hasPin && (notice.private || lock.scope == LockScope.app);
    return (
      // The same each time, and within what Android takes.
      id: notice.id.codeUnits.fold(7, (sum, c) => (sum * 31 + c) & 0x3fffffff),
      at: at.toLocal(),
      title: plain ? notice.kind.title : notice.title,
      text: plain ? 'Open borrd to see more' : notice.text,
      // The system only keeps text.
      page: switch (notice.args) {
        final String args => '${notice.pageId}#$args',
        _ => notice.pageId,
      },
    );
  }
}
