import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../data/settings.dart';
import '../../shell/page_blocks.dart';
import '../../shell/registry.dart';

/// Changes the stored settings, starting from the newest ones.
void saveSettings(
  Repo<Settings> repo,
  String message,
  Settings Function(Settings) change,
) {
  final now = repo.get(Settings.recordId) ?? const Settings();
  repo.save(change(now), base: now, message: message);
}

extension ChangeSettings on WidgetRef {
  void changeSettings(String message, Settings Function(Settings) change) =>
      saveSettings(read(settingsRepoProvider), message, change);
}

const planningNames = {
  PlanningStyle.timeline: 'Timeline',
  PlanningStyle.list: 'List',
  PlanningStyle.both: 'Both',
};

/// Stores the style and arranges Today for it, in one commit. The `agenda`
/// block is the timeline and `todo` the list; other blocks stay as they are.
void choosePlanningStyle(WidgetRef ref, PlanningStyle style) {
  final settings = ref.read(settingsProvider);
  if (settings.planningStyle == style) return;
  final blocks = ref.read(blocksProvider(todayPage));
  final keys = {for (final block in blocks) block.key};
  var view = ref.read(pageBlocksProvider(todayPage));
  PageLayout? layout;
  void arrange(String key, {required bool visible, bool first = false}) {
    if (!keys.contains(key)) return;
    final next = visible ? view.show(key, first: first) : view.hide(key);
    layout = next;
    view = PageBlocks(todayPage, blocks, next);
  }

  final list = style != PlanningStyle.timeline;
  arrange('agenda', visible: style != PlanningStyle.list);
  arrange('todo', visible: list, first: list);

  ref.read(reposProvider).commit(
    'Changed the planning style to ${planningNames[style]}',
    (batch) {
      batch.save(settings.copyWith(planningStyle: style), base: settings);
      if (layout case final layout?) batch.save(layout);
    },
  );
}

/// Saves a value that changes many times in a row, such as typed text, once it
/// has rested, so that the history gets one commit instead of dozens.
class SaveSoon {
  static const wait = Duration(milliseconds: 600);

  Timer? _timer;
  VoidCallback? _save;

  void call(VoidCallback save) {
    _save = save;
    _timer?.cancel();
    _timer = Timer(wait, flush);
  }

  /// Saves now if something is waiting.
  void flush() {
    _timer?.cancel();
    final save = _save;
    _save = null;
    save?.call();
  }

  /// For `State.dispose`, during which providers must not change.
  void dispose() {
    _timer?.cancel();
    if (_save != null) scheduleMicrotask(flush);
  }
}
