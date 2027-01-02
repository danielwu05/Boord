import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/store.dart';
import '../../shell/app_message.dart';

/// The focus timer. It changes each time it is started, stopped or ends, not
/// every second.
final focusProvider = NotifierProvider<FocusTimer, FocusState>(FocusTimer.new);

/// How many rounds there are before the long break.
const focusRounds = 4;

@immutable
class FocusState {
  const FocusState({
    this.focusMinutes = 25,
    this.round = 1,
    this.isBreak = false,
    this.endsAt,
    this.left,
    this.topicId,
    this.unsaved = 0,
  });

  /// 25 with breaks of 5, or 50 with breaks of 10.
  final int focusMinutes;

  /// From 1 to [focusRounds].
  final int round;
  final bool isBreak;

  /// When the time is up, while it runs.
  final DateTime? endsAt;

  /// What is left of a part that is paused. Null while it runs or has not
  /// begun.
  final Duration? left;

  /// What the finished rounds are saved for.
  final String? topicId;

  /// Minutes of finished rounds that had no topic.
  final int unsaved;

  bool get isRunning => endsAt != null;
  bool get hasBegun => isRunning || left != null;

  /// How long the part takes that runs or comes next.
  Duration get length => Duration(
    minutes: !isBreak
        ? focusMinutes
        : round == focusRounds
        ? focusMinutes ~/ 5 * 3
        : focusMinutes ~/ 5,
  );

  Duration remaining(DateTime now) {
    final end = endsAt;
    if (end == null) return left ?? length;
    final time = end.difference(now);
    return time.isNegative ? Duration.zero : time;
  }

  Map<String, Object?> toJson() => {
    'minutes': focusMinutes,
    'round': round,
    'break': isBreak,
    'endsAt': endsAt?.toUtc().toIso8601String(),
    'left': left?.inSeconds,
    'topic': topicId,
    'unsaved': unsaved,
  };

  static FocusState read(String? text) {
    try {
      final map = jsonDecode(text ?? '{}') as Map;
      final left = map['left'] as int?;
      return FocusState(
        focusMinutes: map['minutes'] == 50 ? 50 : 25,
        round: (map['round'] as int? ?? 1).clamp(1, focusRounds),
        isBreak: map['break'] == true,
        endsAt: DateTime.tryParse(map['endsAt'] as String? ?? ''),
        left: left == null ? null : Duration(seconds: left),
        topicId: map['topic'] as String?,
        unsaved: map['unsaved'] as int? ?? 0,
      );
    } catch (_) {
      return const FocusState(); // Written by another version.
    }
  }
}

class FocusTimer extends Notifier<FocusState> {
  static const _key = 'focus';

  Timer? _timer;
  late Store _store;

  @override
  FocusState build() {
    _store = ref.watch(storeProvider);
    ref.onDispose(() => _timer?.cancel());
    final stored = FocusState.read(_store.deviceValue(_key));
    if (stored.isRunning) _wait(stored.endsAt!);
    return stored;
  }

  DateTime get _now => ref.read(clockProvider).now();

  void start() {
    if (state.isRunning) return;
    final end = _now.add(state.remaining(_now));
    _set(round: state.round, isBreak: state.isBreak, endsAt: end);
    _wait(end);
  }

  void pause() {
    if (!state.isRunning) return;
    final left = state.remaining(_now);
    _timer?.cancel();
    _set(round: state.round, isBreak: state.isBreak, left: left);
  }

  /// Starts the whole set of rounds again. What is finished stays saved.
  void reset() {
    _timer?.cancel();
    _set(round: 1, isBreak: false);
  }

  /// Goes to the next part without saving the one that is left.
  void skip() {
    _timer?.cancel();
    _next();
  }

  void setLength(int minutes) {
    if (state.hasBegun) return;
    _set(round: state.round, isBreak: state.isBreak, focusMinutes: minutes);
  }

  /// Saves the finished rounds that had no topic yet as well.
  void setTopic(String? id) {
    final waiting = state.unsaved;
    _set(
      round: state.round,
      isBreak: state.isBreak,
      endsAt: state.endsAt,
      left: state.left,
      topic: () => id,
    );
    if (id != null && waiting > 0) _save(waiting, _now);
  }

  void _next() => state.isBreak
      ? _set(
          round: state.round == focusRounds ? 1 : state.round + 1,
          isBreak: false,
        )
      : _set(round: state.round, isBreak: true);

  void _wait(DateTime end) {
    _timer?.cancel();
    final left = end.difference(_now);
    // At most some seconds, because timers stand still while a device sleeps.
    const most = Duration(seconds: 20);
    _timer = Timer(
      left.isNegative
          ? Duration.zero
          : left < most
          ? left + const Duration(milliseconds: 1)
          : most,
      () => end.isAfter(_now) ? _wait(end) : _finish(end),
    );
  }

  void _finish(DateTime end) {
    final wasBreak = state.isBreak;
    final minutes = state.focusMinutes;
    _next();
    if (!wasBreak) _save(minutes, end);
    ref
        .read(appMessageProvider.notifier)
        .show(
          focusProvider,
          wasBreak
              ? 'The break is over. Ready for the next round?'
              : 'Round done. Time for a break.',
        );
  }

  void _save(int minutes, DateTime at) {
    final topic = ref.read(topicRepoProvider).get(state.topicId ?? '');
    if (topic == null) return _keep(state.unsaved + minutes);
    try {
      ref
          .read(studySessionRepoProvider)
          .save(
            StudySession(
              id: '',
              topicId: topic.id,
              minutes: minutes,
              notes: 'Focus timer',
              at: at,
            ),
            message: 'Logged $minutes min of "${topic.name}" with the timer',
          );
      _keep(0);
    } catch (_) {
      _keep(state.unsaved + minutes); // Tried again with the next topic.
    }
  }

  void _keep(int unsaved) => _set(
    round: state.round,
    isBreak: state.isBreak,
    endsAt: state.endsAt,
    left: state.left,
    unsaved: unsaved,
  );

  void _set({
    required int round,
    required bool isBreak,
    DateTime? endsAt,
    Duration? left,
    int? focusMinutes,
    String? Function()? topic,
    int? unsaved,
  }) {
    state = FocusState(
      round: round,
      isBreak: isBreak,
      endsAt: endsAt,
      left: left,
      focusMinutes: focusMinutes ?? state.focusMinutes,
      topicId: topic == null ? state.topicId : topic(),
      unsaved: unsaved ?? state.unsaved,
    );
    try {
      _store.setDeviceValue(_key, jsonEncode(state.toJson()));
    } catch (_) {
      // The timer also works when it cannot survive a restart.
    }
  }
}
