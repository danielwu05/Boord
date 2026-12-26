import 'package:borrd/shell/module.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/page_top.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart' hide Block;
import 'package:flutter/services.dart' hide TextInput;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Modules with known content, so that these tests do not depend on what the
/// features show.
const testModules = <FeatureModule>[
  _Home(),
  _Plan(),
  _Study(),
  _Private(),
  _End(),
];

ProviderContainer containerOf(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(Navigator).first),
  listen: false,
);

Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> pressWith(
  WidgetTester tester,
  LogicalKeyboardKey modifier,
  LogicalKeyboardKey key,
) async {
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}

Future<void> tapLabel(WidgetTester tester, String label) async {
  final target = find.bySemanticsLabel(label);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// The system's back button. Returns whether the app asked to be closed.
Future<bool> goBack(WidgetTester tester) async {
  var closed = false;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'SystemNavigator.pop') closed = true;
      return null;
    },
  );
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    null,
  );
  return closed;
}

BlockDef _block(
  String key, {
  bool private = false,
  bool startsHidden = false,
}) => BlockDef(
  key: key,
  title: 'Block $key',
  private: private,
  startsHidden: startsHidden,
  builder: (_) => Block(title: 'Title $key', child: Text('Content $key')),
);

class _Home extends FeatureModule {
  const _Home();

  @override
  List<PageDef> get pages => const [
    PageDef(
      id: 'today',
      title: 'Today',
      icon: Icons.today_outlined,
      header: _header,
    ),
  ];

  static Widget _header(BuildContext context) =>
      const PageTop(title: 'Good morning', sub: 'Saturday');

  @override
  List<BlockDef> get todayBlocks => [
    _block('a'),
    BlockDef(
      key: 'b',
      title: 'Block b',
      builder: (_) => const Block(title: 'Title b', child: Counter()),
    ),
    _block('c'),
    _block('spare', startsHidden: true),
  ];
}

class Counter extends StatefulWidget {
  const Counter({super.key});

  @override
  State<Counter> createState() => _CounterState();
}

class _CounterState extends State<Counter> {
  int _count = 0;

  @override
  Widget build(BuildContext context) =>
      Btn('Count $_count', onPressed: () => setState(() => _count++));
}

class _Plan extends FeatureModule {
  const _Plan();

  @override
  List<PageDef> get pages => [
    PageDef(
      id: 'calendar',
      title: 'Calendar',
      icon: Icons.calendar_month_outlined,
      group: NavGroup.plan,
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PageTop(title: 'Calendar page'),
          Text('Args ${argsOf<int>(context)}'),
          const Counter(),
          Btn('Again', onPressed: () => goTo(context, 'calendar', args: 7)),
          const Field(label: 'Note', child: TextInput()),
        ],
      ),
    ),
    PageDef(
      id: 'planner',
      title: 'Planner',
      icon: Icons.checklist_outlined,
      group: NavGroup.plan,
      scrolls: false,
      builder: (_) => ListView(children: const [Text('Planner list')]),
    ),
  ];

  @override
  List<SearchHit> search(Ref ref, String query) => [
    if (textMatches('New event', query))
      const SearchHit.action(title: 'New event', pageId: 'calendar', args: 5),
    for (var i = 1; i <= 7; i++)
      if (textMatches('Lecture $i', query))
        SearchHit(
          kind: 'Events',
          title: 'Lecture $i',
          pageId: 'calendar',
          args: i,
        ),
  ];
}

class _Study extends FeatureModule {
  const _Study();

  @override
  List<PageDef> get pages => [
    PageDef(
      id: 'cards',
      title: 'Flashcards',
      icon: Icons.style_outlined,
      group: NavGroup.study,
      builder: (_) => const PageTop(title: 'Cards page'),
    ),
    PageDef(
      id: 'log',
      title: 'Study log',
      icon: Icons.edit_note_outlined,
      group: NavGroup.study,
      builder: (_) => const PageTop(title: 'Log page'),
    ),
  ];

  @override
  int badge(Ref ref, String pageId) => pageId == 'cards' ? 1234 : 0;
}

class _Private extends FeatureModule {
  const _Private();

  @override
  List<PageDef> get pages => [
    PageDef(
      id: 'diary',
      title: 'Diary',
      icon: Icons.menu_book_outlined,
      group: NavGroup.life,
      private: true,
      builder: (_) => const PageTop(title: 'Diary page'),
    ),
    PageDef(
      id: 'habits',
      title: 'Habits',
      icon: Icons.check_circle_outline,
      group: NavGroup.life,
      builder: (_) => const PageTop(title: 'Habits page'),
    ),
  ];

  @override
  List<BlockDef> get todayBlocks => [_block('diary', private: true)];

  @override
  List<SearchHit> search(Ref ref, String query) => [
    if (textMatches('Secret entry', query))
      const SearchHit(
        kind: 'Diary',
        title: 'Secret entry',
        pageId: 'habits',
        private: true,
      ),
  ];
}

class _End extends FeatureModule {
  const _End();

  @override
  List<PageDef> get pages => [
    PageDef(
      id: 'history',
      title: 'History',
      icon: Icons.history_outlined,
      inNavigation: false,
      builder: (_) => const PageTop(title: 'History page'),
    ),
    PageDef(
      id: 'settings',
      title: 'Settings',
      icon: Icons.settings_outlined,
      builder: (_) => const PageTop(title: 'Settings page'),
    ),
  ];
}
