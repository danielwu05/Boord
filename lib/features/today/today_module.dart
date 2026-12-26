import 'package:flutter/material.dart';

import '../../shell/module.dart';
import 'quick_access.dart';
import 'todo_block.dart';
import 'today_header.dart';

class TodayModule extends FeatureModule {
  const TodayModule();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'today',
      title: 'Today',
      icon: Icons.today_outlined,
      header: _header,
    ),
  ];

  @override
  List<BlockDef> get todayBlocks => const [
    BlockDef(
      key: 'todo',
      title: "Today's list",
      builder: _todo,
      defaultSize: BlockSize.medium,
      // The planning style of a new install is the timeline, which is the
      // calendar's `agenda` block. Choosing another style shows this one.
      startsHidden: true,
    ),
    BlockDef(key: 'quick', title: 'Quick access', builder: _quick),
  ];

  static Widget _header(BuildContext context) => const TodayHeader();
  static Widget _todo(BuildContext context) => const TodoBlock();
  static Widget _quick(BuildContext context) => const QuickAccess();
}
