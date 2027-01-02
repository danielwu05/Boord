import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repo.dart';
import '../../data/settings.dart';
import '../../shell/page_blocks.dart';
import '../../shell/registry.dart';
import '../../shell/unsaved.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';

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
  /// Changes the settings, or says why that failed. Returns whether it worked.
  bool changeSettings(String message, Settings Function(Settings) change) =>
      _tryWrite(
        this,
        () => saveSettings(read(settingsRepoProvider), message, change),
      );
}

/// Runs [write], and says why when it could not be stored. Nothing was changed
/// then, so the page still shows the old choice.
bool _tryWrite(WidgetRef ref, void Function() write) {
  try {
    write();
    return true;
  } catch (error) {
    showBorrdDialog<void>(
      ref.context,
      title: 'Not saved',
      builder: (_) => Text(
        'borrd could not store this setting, so it is still as it was. $error',
      ),
    );
    return false;
  }
}

const planningNames = {
  PlanningStyle.timeline: 'Timeline',
  PlanningStyle.list: 'List',
  PlanningStyle.both: 'Both',
};

/// Stores the style and arranges Today for it, in one commit. The `agenda`
/// block is the timeline and `todo` the list; other blocks stay as they are.
///
/// The list goes on top the first time. After that it keeps the place it has,
/// which the user may have chosen. Choosing the style that is already set
/// brings back its blocks if they were hidden by hand.
void choosePlanningStyle(WidgetRef ref, PlanningStyle style) {
  final settings = ref.read(settingsProvider);
  final isNew = settings.planningStyle != style;
  final blocks = ref.read(blocksProvider(todayPage));
  final keys = {for (final block in blocks) block.key};
  final stored = ref
      .read(pageLayoutsProvider)
      .where((layout) => layout.page == todayPage)
      .firstOrNull;
  var view = PageBlocks(todayPage, blocks, stored);
  PageLayout? layout;
  void arrange(String key, {required bool visible, bool first = false}) {
    final isVisible = view.shown.any((block) => block.key == key);
    if (!keys.contains(key) || isVisible == visible) return;
    if (!visible && !isNew) return;
    final next = visible
        ? view.show(key, first: first, inOldPlace: true)
        : view.hide(key);
    layout = next;
    view = PageBlocks(todayPage, blocks, next);
  }

  final hasPlace = stored?.order.contains('todo') ?? false;
  arrange('agenda', visible: style != PlanningStyle.list);
  arrange('todo', visible: style != PlanningStyle.timeline, first: !hasPlace);

  if (!isNew && layout == null) return;
  _tryWrite(
    ref,
    () => ref.read(reposProvider).commit(
      isNew
          ? 'Changed the planning style to ${planningNames[style]}'
          : 'Showed the blocks of the planning style '
                '${planningNames[style]} on Today again',
      (batch) {
        if (isNew) {
          batch.save(settings.copyWith(planningStyle: style), base: settings);
        }
        if (layout case final layout?) {
          batch.save(layout, base: stored ?? const PageLayout(page: todayPage));
        }
      },
    ),
  );
}

/// Saves a value that changes many times in a row, such as typed text, once it
/// has rested, so that the history gets one commit instead of dozens. It also
/// saves when the app is left or closed, and in [dispose].
class SaveSoon {
  /// [onProblem] gets the reason when saving fails, and null when it works
  /// again. What was not saved is tried again at the next occasion.
  SaveSoon({required Unsaved unsaved, required this.onProblem}) {
    _unwatch = unsaved.watch(() {
      flush();
      return isWaiting;
    });
    _lifecycle = AppLifecycleListener(
      onInactive: flush,
      onHide: flush,
      onPause: flush,
      onDetach: flush,
    );
  }

  static const wait = Duration(milliseconds: 600);

  final ValueChanged<Object?> onProblem;
  late final AppLifecycleListener _lifecycle;
  late final VoidCallback _unwatch;
  Timer? _timer;
  VoidCallback? _save;

  /// Whether something is not saved yet.
  bool get isWaiting => _save != null;

  void call(VoidCallback save) {
    _save = save;
    _timer?.cancel();
    _timer = Timer(wait, flush);
  }

  /// Saves now if something is waiting.
  void flush() {
    _timer?.cancel();
    final save = _save;
    if (save == null) return;
    try {
      save();
      _save = null;
      onProblem(null);
    } catch (error) {
      onProblem(error);
    }
  }

  /// For `State.dispose`.
  void dispose() {
    _unwatch();
    _timer?.cancel();
    _lifecycle.dispose();
    try {
      _save?.call();
    } catch (error, stack) {
      // Too late to show it, and throwing would leave the page half removed.
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack, library: 'borrd'),
      );
    }
    _save = null;
  }
}

/// Says why something typed is not saved.
class NotSaved extends StatelessWidget {
  const NotSaved(this.problem, {super.key});

  /// Null shows nothing.
  final Object? problem;

  @override
  Widget build(BuildContext context) => problem == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Semantics(
            liveRegion: true,
            child: Text(
              'This is not saved yet. borrd tries again when you change it or '
              'leave this page. $problem',
              style: body(context, weight: FontWeight.w700),
            ),
          ),
        );
}
