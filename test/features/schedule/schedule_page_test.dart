import 'package:borrd/data/models.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/features/schedule/schedule_page.dart';
import 'package:borrd/shell/registry.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../calendar/helpers.dart';

const _long =
    'Lecture: introduction to quantum mechanics in room 204, building C, '
    'with Professor Wolfeschlegelsteinhausen';

void main() {
  Future<void> show(
    WidgetTester tester, {
    Size size = const Size(1366, 1200),
    bool edit = true,
  }) async {
    await pumpAt(tester, inShell(const SchedulePage()), size: size);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    if (edit) await press(tester, find.text('Edit'));
  }

  Finder block(String name) => find.bySemanticsLabel(RegExp('^$name, '));
  Finder slot(String day, String time) =>
      find.bySemanticsLabel('Add a block on $day at $time');

  Future<void> drag(
    WidgetTester tester,
    Finder from,
    Finder to, {
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) async {
    final target = tester.getCenter(to);
    final gesture = await tester.startGesture(
      tester.getTopLeft(from) + const Offset(20, 15),
      kind: kind,
    );
    await gesture.moveBy(const Offset(0, 8));
    await tester.pump();
    await gesture.moveTo(target);
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
  }

  testWidgets('adds a block from an empty slot', (tester) async {
    final data = TestData();
    await show(tester);
    await press(tester, slot('Tuesday', '09:00'));
    await tester.enterText(input('Name'), 'Lab');
    await press(tester, find.text('+ Tag'));
    await tester.enterText(find.byType(EditableText).last, 'Chemistry');
    await press(tester, find.text('Review window'));
    await press(tester, find.text('Add block'));
    final lab = data.blocks.single;
    expect((lab.name, lab.day, lab.hour, lab.length), ('Lab', 1, 9, 1));
    // The tag was saved with the block, though Add was not pressed.
    final tag = data.repos.of(RecordTypes.tag).all().single;
    expect(tag.name, 'Chemistry');
    expect(lab.tags, [tag.id]);
    expect(lab.reviews, BlockReviews.window);
    expect(data.messages, [
      'Added "Lab" on Tue 09:00',
      'Added the tag "Chemistry"',
    ]);
  });

  testWidgets('a new block that was not touched is not added', (tester) async {
    final data = TestData();
    await show(tester);
    await press(tester, slot('Tuesday', '09:00'));
    await press(tester, find.text('Close'));
    expect(data.blocks, isEmpty);
    // Typed text is kept, however the dialog closes.
    await press(tester, slot('Tuesday', '09:00'));
    await tester.enterText(input('Name'), 'Lab');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(data.blocks.single.name, 'Lab');
  });

  testWidgets('an edit in the dialog is one commit', (tester) async {
    final data = TestData();
    data.block('Gym', 0, 7, length: 2);
    await show(tester);
    await press(tester, block('Gym'));
    await tester.enterText(input('Name'), 'Swim');
    await press(tester, find.text('Fri').last);
    await press(tester, find.bySemanticsLabel('Starts, 07:00'));
    await press(tester, find.text('22:00').last);
    // Only an hour is left.
    expect(find.bySemanticsLabel('Length, 1 h'), findsOneWidget);
    await press(tester, find.text('Done').last);
    final swim = data.blocks.single;
    expect((swim.name, swim.day, swim.hour, swim.length), ('Swim', 4, 22, 1));
    expect(data.messages, ['Changed "Swim" in the schedule', 'test']);
  });

  for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
    testWidgets('drags to move with ${kind.name}, as one commit', (
      tester,
    ) async {
      final data = TestData();
      data.block('Gym', 0, 8, length: 2);
      await show(tester);
      await drag(tester, block('Gym'), slot('Thursday', '15:00'), kind: kind);
      final gym = data.blocks.single;
      expect((gym.day, gym.hour, gym.length), (3, 15, 2));
      expect(data.messages, ['Moved "Gym" to Thu 15:00', 'test']);
    });
  }

  testWidgets('a dragged block stays within the day', (tester) async {
    final data = TestData();
    data.block('Gym', 0, 8, length: 3);
    await show(tester);
    await drag(tester, block('Gym'), slot('Monday', '22:00'));
    expect(data.blocks.single.hour, 20);
  });

  testWidgets('a drag that the system stops changes nothing', (tester) async {
    final data = TestData();
    data.block('Gym', 0, 8);
    await show(tester);
    final gesture = await tester.startGesture(tester.getCenter(block('Gym')));
    await gesture.moveBy(const Offset(300, 100));
    await tester.pump();
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(data.blocks.single.hour, 8);
    expect(data.messages, hasLength(1));
  });

  testWidgets('copies with Alt, and with the switch', (tester) async {
    final data = TestData();
    data.block('Gym', 0, 8);
    await show(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await drag(tester, block('Gym'), slot('Tuesday', '08:00'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    expect(data.blocks.map((b) => b.day), [0, 1]);
    expect(data.messages.first, 'Copied "Gym" to Tue 08:00');
    await press(tester, find.text('Drag copies'));
    await drag(tester, block('Gym').first, slot('Friday', '08:00'));
    expect(data.blocks.map((b) => b.day), [0, 1, 4]);
  });

  testWidgets('undo and redo, also from the keyboard', (tester) async {
    final data = TestData();
    data.block('Gym', 0, 8);
    await show(tester);
    IconBtn undo() => tester.widget(find.widgetWithIcon(IconBtn, _undoIcon));
    expect(undo().onPressed, isNull);
    await drag(tester, block('Gym'), slot('Tuesday', '10:00'));
    await press(tester, find.bySemanticsLabel('Undo'));
    expect(data.blocks.single.day, 0);
    await press(tester, find.bySemanticsLabel('Redo'));
    expect(data.blocks.single.day, 1);

    Future<void> keys(LogicalKeyboardKey key, {bool shift = false}) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await keys(LogicalKeyboardKey.keyZ);
    expect(data.blocks.single.day, 0);
    await keys(LogicalKeyboardKey.keyZ, shift: true);
    expect(data.blocks.single.day, 1);
    // Not behind a dialog.
    await press(tester, block('Gym'));
    await keys(LogicalKeyboardKey.keyZ);
    expect(data.blocks.single.day, 1);
  });

  testWidgets('removes with a tap, and undo brings it back', (tester) async {
    final data = TestData();
    final gym = data.block('Gym', 0, 8);
    await show(tester);
    await press(tester, find.bySemanticsLabel('Remove blocks'));
    await press(tester, block('Gym'));
    expect(data.blocks, isEmpty);
    await press(tester, find.bySemanticsLabel('Undo'));
    expect(data.blocks, [gym]);
  });

  testWidgets('warns about overlaps and stores them anyway', (tester) async {
    final data = TestData();
    data.block('Gym', 0, 8);
    data.block('Lab', 1, 8, length: 2);
    await show(tester);
    await drag(tester, block('Gym'), slot('Tuesday', '07:00'));
    expect(find.textContaining('Overlaps'), findsNothing);
    await press(tester, block('Gym'));
    await press(tester, find.bySemanticsLabel('Starts, 07:00'));
    await press(tester, find.text('09:00').last);
    expect(find.text('Overlaps Lab on Tuesday.'), findsOneWidget);
    await press(tester, find.text('Done').last);
    expect(data.blocks.last.hour, 9);
    expect(find.textContaining('Overlaps Lab on Tuesday.'), findsOneWidget);
    // Both can still be seen and tapped.
    final areas = [
      for (final name in ['Gym', 'Lab']) tester.getRect(block(name)),
    ];
    expect(areas[0].overlaps(areas[1]), isFalse);
  });

  testWidgets('copies to every weekday in one commit', (tester) async {
    final data = TestData();
    data.block('Gym', 1, 8);
    await show(tester);
    await press(tester, block('Gym'));
    await press(tester, find.text('Copy to every weekday'));
    expect(data.blocks.map((b) => b.day), [0, 1, 2, 3, 4]);
    expect(data.messages, hasLength(2));
    await press(tester, find.bySemanticsLabel('Undo'));
    expect(data.blocks, hasLength(1));
  });

  testWidgets('duplicates and opens the copy, without dragging', (
    tester,
  ) async {
    final data = TestData();
    data.block('Gym', 1, 8);
    await show(tester, size: phone);
    await press(tester, find.text('Tue'));
    await press(tester, find.text('Gym'));
    await press(tester, find.text('Duplicate'));
    expect(data.blocks.map((b) => b.hour), [8, 9]);
    expect(find.text('Edit block'), findsOneWidget);
    await press(tester, find.text('Thu').last);
    await press(tester, find.text('Done').last);
    expect(data.blocks.map((b) => b.day), [1, 3]);
  });

  testWidgets('copying to weekdays names every overlap', (tester) async {
    final data = TestData();
    data.block('Gym', 1, 8);
    data.block('Lab', 0, 8);
    data.block('Choir', 3, 7, length: 2);
    await show(tester);
    await press(tester, block('Gym'));
    await press(tester, find.text('Copy to every weekday'));
    expect(find.textContaining('Overlaps Lab on Monday.'), findsOneWidget);
    expect(find.textContaining('Overlaps Choir on Thursday.'), findsOneWidget);
  });

  testWidgets('a block past midnight keeps its hour when dragged sideways', (
    tester,
  ) async {
    final data = TestData();
    data.block('Night', 0, 22, length: 5);
    await show(tester);
    await drag(tester, block('Night'), slot('Thursday', '22:00'));
    expect((data.blocks.single.day, data.blocks.single.hour), (3, 22));
    await drag(tester, block('Night'), slot('Thursday', '20:00'));
    expect(data.blocks.single.hour, 20);
  });

  testWidgets('keys leave the schedule alone under the lock, and with Alt', (
    tester,
  ) async {
    final data = TestData();
    data.block('Gym', 0, 8);
    final open = ValueNotifier(true);
    addTearDown(open.dispose);
    await pumpAt(
      tester,
      ValueListenableBuilder(
        valueListenable: open,
        builder: (_, on, child) => TickerMode(enabled: on, child: child!),
        child: inShell(const SchedulePage()),
      ),
      size: const Size(1366, 1200),
    );
    await press(tester, find.text('Edit'));
    await drag(tester, block('Gym'), slot('Tuesday', '10:00'));
    Future<void> undo({bool alt = false}) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      if (alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      if (alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    await undo(alt: true);
    expect(data.blocks.single.day, 1);
    open.value = false;
    await tester.pump();
    await undo();
    expect(data.blocks.single.day, 1);
    open.value = true;
    await tester.pump();
    await undo();
    expect(data.blocks.single.day, 0);
  });

  group('when nothing can be written', () {
    final problem = find.textContaining('This could not be saved.');

    testWidgets('the block editor stays open with what was typed', (
      tester,
    ) async {
      final data = TestData();
      await show(tester);
      await press(tester, slot('Tuesday', '09:00'));
      await tester.enterText(input('Name'), 'Lab');
      data.failing.failing = true;
      await press(tester, find.text('Add block'));
      expect(problem, findsOneWidget);
      // Closing keeps edits, so it tries too.
      await press(tester, find.text('Close'));
      expect(find.text('New block'), findsOneWidget);
      expect(find.text('Lab'), findsOneWidget);
      expect(problem, findsOneWidget);
      data.failing.failing = false;
      await press(tester, find.text('Add block'));
      expect(data.blocks.single.name, 'Lab');
      expect(find.text('New block'), findsNothing);
    });

    testWidgets('there is a way out of the block editor', (tester) async {
      final data = TestData();
      data.block('Gym', 0, 8);
      await show(tester);
      await press(tester, block('Gym'));
      expect(find.text('Discard changes'), findsNothing);
      await tester.enterText(input('Name'), 'Lab');
      data.failing.failing = true;
      for (final button in ['Duplicate', 'Copy to every weekday', 'Delete']) {
        await press(tester, find.text(button));
        expect(problem, findsOneWidget, reason: button);
      }
      await press(tester, find.text('Discard changes'));
      expect(find.text('Edit block'), findsNothing);
      expect(data.blocks.single.name, 'Gym');
    });

    testWidgets('drag, remove, undo and redo say so', (tester) async {
      final data = TestData();
      data.block('Gym', 0, 8);
      await show(tester);
      data.failing.failing = true;
      await drag(tester, block('Gym'), slot('Tuesday', '10:00'));
      expect(problem, findsOneWidget);
      data.failing.failing = false;
      await drag(tester, block('Gym'), slot('Tuesday', '10:00'));
      expect(problem, findsNothing);
      data.failing.failing = true;
      await press(tester, find.bySemanticsLabel('Undo'));
      expect(find.textContaining('This could not be undone.'), findsOneWidget);
      data.failing.failing = false;
      await press(tester, find.bySemanticsLabel('Undo'));
      data.failing.failing = true;
      await press(tester, find.bySemanticsLabel('Redo'));
      expect(
        find.textContaining('This could not be done again.'),
        findsOneWidget,
      );
      await press(tester, find.bySemanticsLabel('Remove blocks'));
      await press(tester, block('Gym'));
      expect(problem, findsOneWidget);
      expect(data.blocks.single.day, 0);
    });

    testWidgets('a switch says so and stays', (tester) async {
      final data = TestData();
      await show(tester, edit: false);
      const text = 'Use free time when the windows are full';
      data.failing.failing = true;
      await press(tester, find.text(text));
      expect(problem, findsOneWidget);
      CheckRow row() => tester.widget(find.widgetWithText(CheckRow, text));
      expect(row().value, isTrue);
      data.failing.failing = false;
      await press(tester, find.text(text));
      expect(problem, findsNothing);
      expect(row().value, isFalse);
    });
  });

  testWidgets('works with only a keyboard', (tester) async {
    final data = TestData();
    data.block('Gym', 0, 8);
    await show(tester);
    Future<void> tabTo(bool Function(Pressable) wanted) async {
      for (var i = 0; i < 60; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final at = primaryFocus!.context!
            .findAncestorWidgetOfExactType<Pressable>();
        if (at != null && wanted(at)) return;
      }
      fail('not reached with Tab');
    }

    await tabTo((p) => p.label?.startsWith('Gym,') ?? false);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Edit block'), findsOneWidget);
  });

  testWidgets('looking at the schedule changes nothing', (tester) async {
    final data = TestData();
    data.block('Gym', 0, 8);
    await show(tester, edit: false);
    expect(slot('Tuesday', '08:00'), findsNothing);
    final gesture = await tester.startGesture(tester.getCenter(block('Gym')));
    await gesture.moveBy(const Offset(300, 100));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(data.messages, hasLength(1));
    await press(tester, block('Gym'));
    expect(find.textContaining('Every Monday, 08:00–09:00'), findsOneWidget);
  });

  testWidgets('starts the week as set, and shows hours by type', (
    tester,
  ) async {
    final data = TestData();
    data.save(const Settings().copyWith(weekStart: WeekStart.sunday));
    data.block('Gym', 6, 8, length: 2, reviews: BlockReviews.none);
    await show(tester);
    expect(
      tester.getTopLeft(find.text('Sun')).dx,
      lessThan(tester.getTopLeft(find.text('Mon')).dx),
    );
    expect(
      tester.getCenter(block('Gym')).dx,
      moreOrLessEquals(tester.getCenter(find.text('Sun')).dx, epsilon: 3),
    );
    expect(find.text('2 h'), findsOneWidget);
    await drag(tester, block('Gym'), slot('Monday', '08:00'));
    expect(data.blocks.single.day, 0);
  });

  testWidgets('shows blocks outside the usual hours', (tester) async {
    final data = TestData();
    data.block('Bakery', 0, 4, length: 2);
    data.block('Night', 0, 22, length: 5);
    await show(tester);
    expect(block('Bakery'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('^Night.*22:00–03:00')),
      findsOneWidget,
    );
    await press(tester, block('Bakery'));
    expect(find.bySemanticsLabel('Starts, 04:00'), findsOneWidget);
  });

  testWidgets('the placement switches are saved', (tester) async {
    final data = TestData();
    data.block('Reviews', 5, 19, length: 2, reviews: BlockReviews.window);
    data.cards('Physics', 3);
    await show(tester, edit: false);
    expect(
      find.text('2 h of review windows a week · 3 reviews due today'),
      findsOneWidget,
    );
    await press(tester, find.text('Use free time when the windows are full'));
    await press(tester, find.text('Place reviews in review windows first'));
    final settings = data.repos.of(RecordTypes.settings).all().single;
    expect((settings.useFreeTime, settings.useWindows), (false, false));
    expect(find.textContaining('nothing is placed'), findsOneWidget);
  });

  testWidgets('search finds blocks', (tester) async {
    final data = TestData();
    data.block('Algebra', 0, 8);
    await show(tester, edit: false);
    final hit = containerOf(tester).read(searchProvider('algeb')).single;
    expect((hit.kind, hit.sub), ('Schedule', 'Monday, 08:00–09:00'));
  });

  group('fits everywhere', () {
    void fill(TestData data) {
      for (var day = 0; day < 7; day++) {
        data.block(
          '$_long $day',
          day,
          8,
          reviews: BlockReviews.values[day % 3],
        );
        data.block(_long, day, 10, length: 3, reviews: BlockReviews.window);
      }
      for (var i = 0; i < 3; i++) {
        data.block('$_long $i', 5, 15 + i, length: 2);
      }
      data.save(const Settings().copyWith(time24: false));
    }

    for (final full in [false, true]) {
      for (final edit in [false, true]) {
        testWidgets('${full ? 'long' : 'empty'}, ${edit ? 'edit' : 'view'}', (
          tester,
        ) async {
          final data = TestData();
          if (full) fill(data);
          await expectNoOverflowEverywhere(
            tester,
            (_) => inShell(_Pressed([if (edit) 'Edit'])),
          );
        });
      }
    }

    testWidgets('editor', (tester) async {
      fill(TestData());
      await expectNoOverflowEverywhere(
        tester,
        (_) => inShell(const _Pressed(['Edit', _long])),
      );
      expect(find.text('Edit block'), findsOneWidget);
    });
  });

  for (final (name, size) in [
    ('phone', const Size(390, 1100)),
    ('tablet', const Size(820, 1300)),
    ('desktop', const Size(1366, 1250)),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('shot $name ${brightness.name}', (tester) async {
        final data = TestData();
        for (final day in [0, 2, 4]) {
          data.block('Gym', day, 7, reviews: BlockReviews.none);
          data.block('Thermodynamics lecture', day, 9, length: 2);
        }
        for (var day = 0; day < 7; day++) {
          data.block('Reviews', day, 19, reviews: BlockReviews.window);
          data.block(
            'Study',
            day,
            16,
            length: 2,
            reviews: BlockReviews.allowed,
          );
        }
        data.block('Reading club', 5, 11, length: 2);
        data.block('Lunch', 5, 12, reviews: BlockReviews.none);
        await pumpAt(
          tester,
          inShell(const SchedulePage()),
          size: size,
          brightness: brightness,
        );
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        await press(tester, find.text('Edit'));
        await shot(tester, 'schedule-$name-${brightness.name}');
        await press(tester, find.text('Reading club'));
        await shot(tester, 'schedule-$name-${brightness.name}-dialog');
      });
    }
  }
}

const _undoIcon = Icons.undo;

/// The schedule after taps on what has these texts.
class _Pressed extends StatefulWidget {
  const _Pressed(this.texts);

  final List<String> texts;

  @override
  State<_Pressed> createState() => _PressedState();
}

class _PressedState extends State<_Pressed> {
  @override
  void initState() {
    super.initState();
    _next(0);
  }

  void _next(int index) {
    if (index == widget.texts.length) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      var done = false;
      void visit(Element element) {
        if (done) return;
        if (element.widget case Text(:final data)
            when data == widget.texts[index]) {
          element.findAncestorWidgetOfExactType<Pressable>()?.onTap?.call();
          done = true;
          return;
        }
        element.visitChildren(visit);
      }

      context.visitChildElements(visit);
      _next(index + 1);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) => const SchedulePage();
}
