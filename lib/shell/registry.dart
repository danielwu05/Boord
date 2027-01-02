import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/calendar/calendar_module.dart';
import '../features/cards/cards_module.dart';
import '../features/diary/diary_module.dart';
import '../features/exam/exam_module.dart';
import '../features/gym/gym_module.dart';
import '../features/habits/habits_module.dart';
import '../features/history/history_module.dart';
import '../features/life/life_module.dart';
import '../features/log/log_module.dart';
import '../features/plan/plan_module.dart';
import '../features/mail/mail_module.dart';
import '../features/planner/planner_module.dart';
import '../features/reader/reader_module.dart';
import '../features/review/review_module.dart';
import '../features/schedule/schedule_module.dart';
import '../features/settings/settings_module.dart';
import '../features/stats/stats_module.dart';
import '../features/sync/sync_module.dart';
import '../features/today/today_module.dart';
import '../features/topics/topics_module.dart';
import '../features/updates/updates_module.dart';
import '../features/weather/weather_module.dart';
import 'module.dart';

/// Every module, in the order of the navigation. Pages without a group come
/// above the groups when their module does, and below them otherwise.
const registry = <FeatureModule>[
  TodayModule(),
  CalendarModule(),
  ScheduleModule(),
  PlannerModule(),
  MailModule(),
  PlanModule(),
  CardsModule(),
  ReviewModule(),
  LogModule(),
  TopicsModule(),
  ReaderModule(),
  ExamModule(),
  StatsModule(),
  DiaryModule(),
  HabitsModule(),
  GymModule(),
  LifeModule(),
  HistoryModule(),
  SyncModule(),
  WeatherModule(),
  UpdatesModule(),
  SettingsModule(),
];

/// The page that shows every module's `todayBlocks`.
const todayPage = 'today';

/// Today's blocks, first to last, until the user moves them. Blocks that are
/// not named here come after these.
const todayOrder = [
  'review',
  'recap',
  'agenda',
  'habits',
  'study',
  'tasks',
  'diary',
  'sync',
  'weather',
  'note',
  'gym',
  'todo',
  'quick',
  'focus',
  'examc',
  'fcast',
];

/// The modules in use. Tests can override it.
final modulesProvider = Provider<List<FeatureModule>>((ref) => registry);

/// Whether everything marked `private` is hidden. The app lock sets it.
final privateHiddenProvider = NotifierProvider<PrivateHidden, bool>(
  PrivateHidden.new,
);

class PrivateHidden extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool hidden) => state = hidden;
}

/// The pages that can be opened now, in the order of the navigation.
final pagesProvider = Provider<List<PageDef>>((ref) {
  final hidden = ref.watch(privateHiddenProvider);
  return List.unmodifiable([
    for (final module in ref.watch(modulesProvider))
      for (final page in module.pages)
        if (!hidden || !page.private) page,
  ]);
});

/// The page with an id, or null when there is none or it is hidden.
final pageProvider = Provider.family<PageDef?, String>((ref, id) {
  for (final page in ref.watch(pagesProvider)) {
    if (page.id == id) return page;
  }
  return null;
});

/// The number on a page's navigation button; 0 when there is none.
final badgeProvider = Provider.family<int, String>((ref, pageId) {
  if (ref.watch(pageProvider(pageId)) == null) return 0;
  for (final module in ref.watch(modulesProvider)) {
    if (module.pages.any((page) => page.id == pageId)) {
      return module.badge(ref, pageId);
    }
  }
  return 0;
});

/// Every block of a page, also the private ones, in their default order. To show
/// them use `pageBlocksProvider`.
final blocksProvider = Provider.family<List<BlockDef>, String>((ref, pageId) {
  final blocks = [...?ref.watch(pageProvider(pageId))?.blocks];
  if (pageId == todayPage) {
    for (final module in ref.watch(modulesProvider)) {
      blocks.addAll(module.todayBlocks);
    }
    int place(BlockDef block) {
      final at = todayOrder.indexOf(block.key);
      return at < 0 ? todayOrder.length : at;
    }

    final before = {for (final (i, block) in blocks.indexed) block: i};
    blocks.sort((a, b) {
      final order = place(a) - place(b);
      return order != 0 ? order : before[a]! - before[b]!;
    });
  }
  return List.unmodifiable(blocks);
});

/// What the modules find for a trimmed query.
final searchProvider = Provider.autoDispose.family<List<SearchHit>, String>((
  ref,
  query,
) {
  final hidden = ref.watch(privateHiddenProvider);
  bool shown(SearchHit hit) =>
      (!hidden || !hit.private) &&
      (query.isNotEmpty || hit.kind == SearchHit.actions) &&
      (hit.pageId == null || ref.watch(pageProvider(hit.pageId!)) != null);
  return List.unmodifiable([
    for (final module in ref.watch(modulesProvider))
      ...module.search(ref, query).where(shown),
  ]);
});
