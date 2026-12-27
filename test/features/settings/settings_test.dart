import 'package:borrd/core/clock.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/settings/contrast.dart';
import 'package:borrd/features/settings/settings_module.dart';
import 'package:borrd/features/settings/settings_page.dart';
import 'package:borrd/features/settings/style_grid.dart';
import 'package:borrd/shell/module.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/page_blocks.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/shell/undo.dart';
import 'package:borrd/theme/styles.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../diary/helpers.dart' show FailingStore;
import 'pump_app.dart';

void main() {
  late FakeClock clock;
  late Store store;
  setUp(() {
    clock = FakeClock(testTime);
    store = Store.memory(clock: clock);
    addTearDown(store.close);
  });

  Settings stored() =>
      Repos(store, clock: clock).of(RecordTypes.settings).get('settings') ??
      const Settings();
  void save(Settings settings) => Repos(
    store,
    clock: clock,
  ).of(RecordTypes.settings).save(settings, message: 'Set up');

  Future<void> show(WidgetTester tester, {Object? args}) => pumpWith(
    tester,
    const SettingsPage(),
    store: store,
    clock: clock,
    args: args,
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('every choice is stored at once, in a commit of its own', (
    tester,
  ) async {
    await show(tester);
    final before = store.history().length;
    final taps = <String, bool Function(Settings)>{
      'Dark': (s) => s.theme == ThemeMode.dark,
      '130%': (s) => s.textSize == 130,
      'Round': (s) => s.corners == 1.6,
      'Sunday': (s) => s.weekStart == WeekStart.sunday,
      '12-hour': (s) => !s.time24,
      '2026-12-24': (s) => s.dateFormat == DateOrder.ymd,
      '95%': (s) => s.targetRecall == 0.95,
      'No limit': (s) => s.dailyCap == 0,
      '40': (s) => s.newPerDay == 40,
    };
    for (final MapEntry(:key, :value) in taps.entries) {
      await tap(tester, find.text(key));
      expect(value(stored()), isTrue, reason: key);
    }
    expect(store.history(), hasLength(before + taps.length));
    expect(store.history(limit: 1).single.message, contains('40'));
  });

  testWidgets('choices are still there after a restart', (tester) async {
    await show(tester);
    await tap(tester, find.text('Brutalist'));
    await show(tester);
    expect(find.text(styleNames[StyleId.brutalist]!.$2), findsOneWidget);
    expect(
      tester
          .widget<Pressable>(
            find
                .ancestor(
                  of: find.text('Brutalist'),
                  matching: find.byType(Pressable),
                )
                .first,
          )
          .selected,
      isTrue,
    );
  });

  testWidgets('all nine styles are drawn in their own look, three in a row', (
    tester,
  ) async {
    await pumpAt(
      tester,
      const SingleChildScrollView(child: SettingsPage()),
      store: store,
    );
    final tops = <double>{};
    for (final (name, _) in styleNames.values) {
      expect(find.text(name), findsOneWidget);
      tops.add(
        tester
            .getTopLeft(
              find
                  .ancestor(
                    of: find.text(name),
                    matching: find.byType(Pressable),
                  )
                  .first,
            )
            .dy,
      );
    }
    expect(tops, hasLength(3));
    TextStyle style(String name) => tester.widget<Text>(find.text(name)).style!;
    expect(style('Tech').fontFamily, 'JetBrains Mono');
    expect(style('Terracotta').fontFamily, 'Nunito');
  });

  testWidgets('previews follow the font the user chose', (tester) async {
    save(const Settings().copyWith(font: 'Fredoka'));
    await show(tester);
    final style = tester.widget<Text>(find.text('Tech')).style!;
    expect(style.fontFamily, 'Fredoka');
  });

  testWidgets('resetting the style keeps the theme and text size', (
    tester,
  ) async {
    save(
      const Settings().copyWith(
        style: StyleId.tech,
        accent: const Color(0xff112233),
        font: 'Inter',
        corners: 0,
        theme: ThemeMode.light,
        textSize: 130,
      ),
    );
    await show(tester);
    await tap(tester, find.text('Reset style'));
    expect(
      stored(),
      const Settings().copyWith(theme: ThemeMode.light, textSize: 130),
    );
    expect(find.text('Reset style'), findsNothing);
  });

  testWidgets('resetting the style can be undone, also after leaving', (
    tester,
  ) async {
    final old = const Settings().copyWith(
      style: StyleId.tech,
      accent: const Color(0xff112233),
      font: 'Inter',
      corners: 0,
    );
    save(old);
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await pumpWith(
      tester,
      Column(
        children: [
          ValueListenableBuilder(
            valueListenable: shown,
            builder: (_, on, _) => on ? const SettingsPage() : const SizedBox(),
          ),
          const UndoHost(),
        ],
      ),
      store: store,
      clock: clock,
    );
    await tap(tester, find.text('Reset style'));
    expect(stored(), const Settings());
    expect(find.text('Reset the style.'), findsOneWidget);
    // Changed after the reset, so undoing leaves it alone.
    await tap(tester, find.text('Dark'));
    shown.value = false;
    await tester.pump();
    await tap(tester, find.text('Undo'));
    expect(stored(), old.copyWith(theme: ThemeMode.dark));
  });

  testWidgets('undoing a reset leaves a style chosen since alone', (
    tester,
  ) async {
    save(const Settings().copyWith(style: StyleId.tech, corners: 0));
    await pumpWith(
      tester,
      const Column(children: [SettingsPage(), UndoHost()]),
      store: store,
      clock: clock,
    );
    await tap(tester, find.text('Reset style'));
    save(stored().copyWith(style: StyleId.ios));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Undo'));
    expect(stored(), const Settings().copyWith(style: StyleId.ios, corners: 0));
  });

  group('what cannot be stored', () {
    late FailingStore broken;

    Future<void> showBroken(WidgetTester tester) async {
      broken = FailingStore(store);
      await pumpWith(
        tester,
        const Column(children: [SettingsPage(), UndoHost()]),
        store: broken,
        clock: clock,
      );
    }

    testWidgets('is said, and the old choice stays', (tester) async {
      save(const Settings().copyWith(corners: 0));
      await showBroken(tester);
      broken.failing = true;
      for (final choice in ['Dark', 'Tech', 'List', '95%', 'Reset style']) {
        await tap(tester, find.text(choice));
        expect(find.textContaining('disk full'), findsOneWidget);
        await tap(tester, find.text('Close'));
      }
      expect(find.text('Undo'), findsNothing);
      expect(stored(), const Settings().copyWith(corners: 0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('keeps the typed name, and saves it later', (tester) async {
      await showBroken(tester);
      broken.failing = true;
      await tester.enterText(find.byType(TextField), 'Ana');
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('disk full'), findsOneWidget);
      expect(find.text('Ana'), findsOneWidget);
      broken.failing = false;
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(find.textContaining('disk full'), findsNothing);
      expect(stored().userName, 'Ana');
    });

    testWidgets('keeps the chosen colour, and saves it on closing', (
      tester,
    ) async {
      await showBroken(tester);
      await tap(tester, find.text('Choose a colour'));
      broken.failing = true;
      final code = find.descendant(
        of: find.byKey(const Key('dialog')),
        matching: find.byType(TextField),
      );
      await tester.enterText(code, '006400');
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('disk full'), findsOneWidget);
      broken.failing = false;
      await tap(tester, find.text('Close'));
      expect(stored().accent, const Color(0xff006400));
    });
  });

  group('the name', () {
    testWidgets('is stored once typing rests', (tester) async {
      await show(tester);
      final before = store.history().length;
      for (final text in ['A', 'An', 'Ana ']) {
        await tester.enterText(find.byType(TextField), text);
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(stored().userName, '');
      await tester.pump(const Duration(seconds: 1));
      expect(stored().userName, 'Ana');
      expect(store.history(), hasLength(before + 1));
    });

    for (final leave in [
      AppLifecycleState.inactive,
      AppLifecycleState.detached,
    ]) {
      testWidgets('is stored when the app is ${leave.name} at once', (
        tester,
      ) async {
        await show(tester);
        await tester.enterText(find.byType(TextField), 'Ana');
        if (leave == AppLifecycleState.detached) {
          await tester.binding.handleRequestAppExit();
        } else {
          tester.binding.handleAppLifecycleStateChanged(leave);
          addTearDown(
            () => tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.resumed,
            ),
          );
        }
        expect(stored().userName, 'Ana');
      });
    }

    testWidgets('is stored when the page closes at once', (tester) async {
      await show(tester);
      await tester.enterText(find.byType(TextField), 'Ana');
      await tester.pumpWidget(const SizedBox());
      expect(stored().userName, 'Ana');
    });
  });

  group('the accent', () {
    testWidgets('can be typed, and goes back to the style', (tester) async {
      await show(tester);
      await tap(tester, find.text('Choose a colour'));
      final code = find.descendant(
        of: find.byKey(const Key('dialog')),
        matching: find.byType(TextField),
      );
      await tester.enterText(code, '#12');
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('A colour code has six'), findsOneWidget);
      expect(stored().accent, isNull);
      await tester.enterText(code, '006400');
      await tester.pump(const Duration(seconds: 1));
      expect(stored().accent, const Color(0xff006400));
      await tap(tester, find.text('Close'));
      expect(find.text('#006400'), findsOneWidget);
      await tap(tester, find.text("Use the style's colour"));
      expect(stored().accent, isNull);
    });

    testWidgets('sliding makes one commit', (tester) async {
      await show(tester);
      await tap(tester, find.text('Choose a colour'));
      final before = store.history().length;
      final slider = find.byType(Slider).first;
      await tester.ensureVisible(slider);
      await tester.pumpAndSettle();
      await tester.drag(slider, const Offset(-120, 0));
      await tester.pump(const Duration(seconds: 1));
      expect(stored().accent, isNotNull);
      expect(store.history(), hasLength(before + 1));
    });

    testWidgets('warns when it is hard to read, and only then', (tester) async {
      save(
        const Settings().copyWith(
          accent: const Color(0xffffff66),
          theme: ThemeMode.light,
        ),
      );
      await show(tester);
      final warning = find.textContaining('hard to read with Classic in light');
      expect(warning, findsOneWidget);
      await tap(tester, find.text('Dark'));
      expect(warning, findsNothing);
      await tap(tester, find.text('System'));
      expect(warning, findsOneWidget);
    });
  });

  test('contrast is measured as in WCAG', () {
    expect(contrast(Colors.black, Colors.white), closeTo(21, 0.01));
    expect(contrast(Colors.white, Colors.white), 1);
  });

  group('the planning style', () {
    final modules = [
      FakeModule(
        pages: [fakePage('today', 'Today')],
        todayBlocks: [
          fakeBlock('habits'),
          fakeBlock('agenda'),
          fakeBlock('gym'),
          BlockDef(
            key: 'todo',
            title: "Today's list",
            startsHidden: true,
            defaultSize: BlockSize.medium,
            builder: (_) => const SizedBox(),
          ),
        ],
      ),
    ];

    testWidgets('arranges only its two blocks, in the same commit', (
      tester,
    ) async {
      final container = await pumpWith(
        tester,
        const SettingsPage(),
        store: store,
        clock: clock,
        modules: modules,
      );
      List<String> shown() => [
        for (final b in container.read(pageBlocksProvider('today')).shown)
          b.key,
      ];
      container
          .read(pageLayoutRepoProvider)
          .save(
            container.read(pageBlocksProvider('today')).moveTo('gym', 'habits'),
            message: 'Moved a block',
          );
      expect(shown(), ['agenda', 'gym', 'habits']);
      final before = store.history().length;

      await tap(tester, find.text('List'));
      expect(shown(), ['todo', 'gym', 'habits']);
      expect(stored().planningStyle, PlanningStyle.list);
      expect(store.history(), hasLength(before + 1));

      await tap(tester, find.text('Both'));
      expect(shown(), ['todo', 'agenda', 'gym', 'habits']);

      await tap(tester, find.text('Timeline'));
      expect(shown(), ['agenda', 'gym', 'habits']);
      expect(store.history(), hasLength(before + 3));
    });

    testWidgets('leaves the list where the user put it', (tester) async {
      final container = await pumpWith(
        tester,
        const SettingsPage(),
        store: store,
        clock: clock,
        modules: modules,
      );
      List<String> shown() => [
        for (final b in container.read(pageBlocksProvider('today')).shown)
          b.key,
      ];
      void arrange(PageLayout Function(PageBlocks) change) => container
          .read(pageLayoutRepoProvider)
          .save(
            change(container.read(pageBlocksProvider('today'))),
            message: 'Arranged',
          );
      await tap(tester, find.text('Both'));
      arrange((view) => view.moveTo('todo', 'gym'));
      expect(shown(), ['agenda', 'habits', 'gym', 'todo']);
      await tap(tester, find.text('List'));
      expect(shown(), ['habits', 'gym', 'todo']);
      await tap(tester, find.text('Timeline'));
      await tap(tester, find.text('Both'));
      expect(shown(), ['agenda', 'habits', 'gym', 'todo']);

      // Pressing the current style brings back what was hidden by hand.
      arrange((view) => view.hide('todo'));
      final before = store.history().length;
      await tap(tester, find.text('Both'));
      expect(shown(), ['agenda', 'habits', 'gym', 'todo']);
      expect(store.history(), hasLength(before + 1));
      await tap(tester, find.text('Both'));
      expect(store.history(), hasLength(before + 1));
    });

    testWidgets('leads to Today', (tester) async {
      final container = await pumpWith(
        tester,
        const SettingsPage(),
        store: store,
        clock: clock,
        modules: modules,
      );
      await tap(tester, find.text('See it on Today'));
      expect(container.read(navProvider).page, 'today');
    });
  });

  testWidgets('opens at a section', (tester) async {
    await show(tester, args: 'planning');
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Planning style')).dy, lessThan(768));
  });

  testWidgets('works with the keyboard alone', (tester) async {
    await show(tester);
    final light = find.ancestor(
      of: find.text('Light'),
      matching: find.byType(Pressable),
    );
    for (var i = 0; i < 20; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final focused = FocusManager.instance.primaryFocus?.context;
      if (focused != null &&
          find
              .descendant(
                of: light,
                matching: find.byElementPredicate((e) => e == focused),
              )
              .evaluate()
              .isNotEmpty) {
        break;
      }
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(stored().theme, ThemeMode.light);
  });

  testWidgets('search finds sections by what is in them', (tester) async {
    final container = await pumpWith(
      tester,
      const SettingsPage(),
      store: store,
      clock: clock,
      modules: const [SettingsModule()],
    );
    List<Object?> found(String query) => [
      for (final hit in container.read(searchProvider(query))) hit.args,
    ];
    expect(found('dark'), ['appearance']);
    expect(found('week'), ['region']);
    expect(found('new cards'), ['study']);
    expect(found(''), isEmpty);
    expect(found('zzz'), isEmpty);
  });

  testWidgets('fits everywhere', (tester) async {
    save(
      const Settings().copyWith(
        userName: 'A very long name that goes on and on and on, longer than it',
        accent: const Color(0xffffff66),
        style: StyleId.highContrast,
        planningStyle: PlanningStyle.list,
      ),
    );
    useStore(store);
    await expectNoOverflowEverywhere(
      tester,
      (_) => const SingleChildScrollView(child: SettingsPage()),
    );
  });
}
