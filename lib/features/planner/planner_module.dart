import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/providers.dart';
import '../../shell/module.dart';
import 'planner_data.dart';
import 'planner_page.dart';
import 'planner_today.dart';

class PlannerModule extends FeatureModule {
  const PlannerModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'planner',
      title: 'Planner',
      icon: Icons.checklist_outlined,
      group: NavGroup.plan,
      builder: _build,
    ),
  ];

  @override
  List<BlockDef> get todayBlocks => const [
    BlockDef(key: 'tasks', title: 'Plan', builder: _plan),
  ];

  static Widget _build(BuildContext context) => const PlannerPage();
  static Widget _plan(BuildContext context) => const PlanBlock();

  @override
  List<SearchHit> search(Ref ref, String query) {
    const actions = [
      SearchHit.action(
        title: 'New task',
        pageId: 'planner',
        args: Task(id: '', title: ''),
      ),
      SearchHit.action(
        title: 'New goal',
        pageId: 'planner',
        args: Goal(id: '', title: ''),
      ),
    ];
    final hits = [
      for (final action in actions)
        if (textMatches(action.title, query)) action,
    ];
    if (query.isEmpty) return hits;
    final today = ref.watch(todayProvider);
    final order = ref.watch(settingsProvider.select((s) => s.dateFormat));
    return [
      ...hits,
      for (final task in inPlannerOrder(ref.watch(tasksProvider)))
        if (textMatches(task.title, query))
          SearchHit(
            kind: 'Tasks',
            title: task.title,
            sub: task.doneAt != null
                ? 'Done'
                : switch (task.due) {
                    final due? =>
                      '${isOverdue(task, today) ? 'Overdue' : 'Due'} · '
                          '${dayText(due, order, today)}',
                    null => null,
                  },
            pageId: 'planner',
            args: task,
          ),
      for (final goal in ref.watch(goalsProvider))
        if (textMatches(goal.title, query))
          SearchHit(
            kind: 'Goals',
            title: goal.title,
            sub: '${goal.percent}%',
            pageId: 'planner',
            args: goal,
          ),
    ];
  }
}
