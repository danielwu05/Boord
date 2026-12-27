import 'dart:ui' show CheckedState, Tristate;

import 'package:borrd/theme/borrd_theme.dart';
import 'package:borrd/theme/styles.dart';
import 'package:borrd/ui/list_row.dart' show RowLine;
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart' show Icons, SelectionArea;
import 'package:flutter/semantics.dart' show SemanticsData, SemanticsNode;
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, LogicalKeyboardKey, SystemChannels;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';

const long =
    'Thermodynamics and statistical mechanics for engineers, second edition '
    'part two, chapter 9';
final unbroken = 'x' * 90;

Widget page(List<Widget> children) => SingleChildScrollView(
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  ),
);

void main() {
  test('the long label has 90 characters', () => expect(long.length, 90));

  group('nothing overflows with a long label:', () {
    final components = <String, Widget Function(String)>{
      'Block': (s) => Block(
        title: s,
        trailing: Text(s),
        child: Block(title: s, child: Text(s)),
      ),
      'Btn': (s) => Wrap(
        children: [
          Btn(s, onPressed: () {}, primary: true),
          Btn(s, onPressed: () {}, small: true, icon: Icons.add),
          Btn(s),
        ],
      ),
      'IconBtn': (s) => IconBtn(Icons.add, label: s, onPressed: () {}),
      'Seg': (s) => Seg<int>(
        options: [(0, s), (1, 'Week'), (2, s)],
        value: 0,
        onChanged: (_) {},
      ),
      'MultiSeg': (s) => MultiSeg<int>(
        options: [(0, s), (1, 'Week'), (2, s)],
        values: const {0, 1},
        onChanged: (_) {},
      ),
      'CheckBox': (s) => CheckBox(value: true, label: s, onChanged: (_) {}),
      'CheckRow': (s) => CheckRow(
        value: true,
        onChanged: (_) {},
        text: s,
        sub: s,
        trailing: Text(s),
      ),
      'ListRow': (s) => page([
        ListRow(leading: Text(s), text: s, sub: s, trailing: Text(s)),
        ListRow(
          text: s,
          onTap: () {},
          trailing: OpensInFull(child: ChipLabel(s)),
        ),
        ListRow(
          text: s,
          trailing: const ProgressBar(0.4, width: 90, label: 'Recall'),
        ),
      ]),
      'ChipLabel': (s) =>
          Wrap(children: [ChipLabel(s), ChipLabel(s, accent: true)]),
      'ChipLabel with a dot': (s) =>
          ChipLabel(s, dotColor: const Color(0xff00aa00)),
      'TagPill': (s) => Wrap(
        children: [
          TagPill(s, count: 12840, selected: true, onTap: () {}),
          TagPill(s, dotColor: const Color(0xff00aa00)),
          TagPill(s, dashed: true, onTap: () {}),
        ],
      ),
      'BigNumber': (s) => Row(
        children: [
          Expanded(
            child: BigNumber(value: s, label: s),
          ),
        ],
      ),
      'ProgressBar': (s) => ProgressBar(0.5, label: s),
      'Field': (s) => page([
        Field(
          label: s,
          child: TextInput(hint: s),
        ),
        Field(
          label: s,
          child: TextInput(initialValue: s, maxLines: 4),
        ),
      ]),
      'SelectInput': (s) => SelectInput<int>(
        options: [(0, s), (1, 'Week')],
        value: 0,
        onChanged: (_) {},
      ),
      'EventChip': (s) => page([
        EventChip(color: Color(0xff2f7de1), text: s),
        EventChip(color: Color(0xff2f7de1), text: s),
        EventChip(color: Color(0xff2f7de1), text: s, onTap: () {}),
      ]),
      'Empty': Empty.new,
      'MoreLine': (_) => const MoreLine(1234567890123456),
      'ExpandableText': (s) => page([ExpandableText(s)]),
      'PageHeader': (s) => PageHeader(
        title: s,
        sub: s,
        actions: [
          Seg<int>(
            options: const [(7, '7 days'), (30, '30 days'), (365, 'Year')],
            value: 7,
            onChanged: (_) {},
          ),
          Btn(s, onPressed: () {}),
          Btn('Add', onPressed: () {}, primary: true),
        ],
      ),
      'TwoCol': (s) => TwoCol(
        first: Block(title: s, child: Text(s)),
        second: Block(title: s, child: Text(s)),
      ),
    };
    components.forEach((name, build) {
      testWidgets(name, (tester) async {
        for (final label in [long, unbroken]) {
          await expectNoOverflowEverywhere(tester, (_) => page([build(label)]));
        }
      });
    });
  });

  group('ExpandableText', () {
    Finder tappable() => find.descendant(
      of: find.byType(ExpandableText),
      matching: find.byType(Text),
    );

    testWidgets('cut-off text opens in full on tap and closes again', (
      tester,
    ) async {
      await pumpAt(tester, page([const ExpandableText(long)]));
      final cut = tester.getSize(tappable()).height;
      await tester.tap(tappable());
      await tester.pump();
      expect(tester.getSize(tappable()).height, greaterThan(cut * 1.9));
      await tester.tap(tappable());
      await tester.pump();
      expect(tester.getSize(tappable()).height, cut);
    });

    testWidgets('opens with the keyboard', (tester) async {
      await pumpAt(tester, page([const ExpandableText(long)]));
      final cut = tester.getSize(tappable()).height;
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(tester.getSize(tappable()).height, greaterThan(cut));
    });

    testWidgets('text that fits takes no focus', (tester) async {
      await pumpAt(
        tester,
        page([const ExpandableText('Short'), Btn('Next', onPressed: () {})]),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(ringAround('Next'), findsOneWidget);
    });

    testWidgets('becomes tappable when the window gets narrower', (
      tester,
    ) async {
      await pumpAt(tester, page([const ExpandableText(long)]), size: desktop);
      final line = tester.getSize(tappable()).height;
      tester.view.physicalSize = phone;
      await tester.pumpAndSettle();
      expect(tester.getSize(tappable()).height, line);
      await tester.tap(tappable());
      await tester.pump();
      expect(tester.getSize(tappable()).height, greaterThan(line));
    });

    group('in a box of fixed size', () {
      // The paragraph is then laid out again without its parents.
      Future<void> expectOpens(
        WidgetTester tester,
        Widget Function(BuildContext context, bool changed) build,
      ) async {
        final changed = ValueNotifier(false);
        addTearDown(changed.dispose);
        await pumpAt(
          tester,
          Center(
            child: SizedBox(
              width: 200,
              height: 60,
              child: ValueListenableBuilder(
                valueListenable: changed,
                builder: (context, changed, _) => build(context, changed),
              ),
            ),
          ),
        );
        Pressable pressable() => tester.widget(find.byType(Pressable));
        expect(pressable().onTap, isNull);
        changed.value = true;
        await tester.pump();
        await tester.pump();
        expect(pressable().onTap, isNotNull);
      }

      testWidgets('it notices longer text', (tester) async {
        await expectOpens(
          tester,
          (_, changed) => ExpandableText(changed ? long : 'Short'),
        );
      });

      testWidgets('it notices a larger inherited style', (tester) async {
        const text = ExpandableText('Entropy and heat');
        await expectOpens(
          tester,
          (context, changed) => DefaultTextStyle(
            style: DefaultTextStyle.of(context).style
                .copyWith(fontSize: changed ? 40 : 16),
            child: text,
          ),
        );
      });
    });

    testWidgets('new text that fits is not tappable, not even for a frame', (
      tester,
    ) async {
      final text = ValueNotifier(long);
      addTearDown(text.dispose);
      await pumpAt(
        tester,
        page([
          ValueListenableBuilder(
            valueListenable: text,
            builder: (_, text, _) => ExpandableText(text),
          ),
        ]),
      );
      Pressable pressable() => tester.widget(find.byType(Pressable));
      expect(pressable().onTap, isNotNull);
      text.value = 'Short';
      await tester.pump();
      expect(pressable().onTap, isNull);
      // And cut text after cut text still opens.
      text.value = long;
      await tester.pump();
      await tester.pump();
      expect(pressable().onTap, isNotNull);
      text.value = '$long again';
      await tester.pump();
      await tester.pump();
      expect(pressable().onTap, isNotNull);
    });

    testWidgets('works in a selection area', (tester) async {
      await pumpAt(
        tester,
        SelectionArea(child: page([const ExpandableText(long)])),
      );
      final cut = tester.getSize(tappable()).height;
      await tester.tap(tappable());
      await tester.pump();
      expect(tester.getSize(tappable()).height, greaterThan(cut));
    });

    testWidgets('large text wraps instead of being cut', (tester) async {
      await pumpAt(tester, page([const ExpandableText(long)]), textScale: 1.6);
      expect(tester.getSize(tappable()).height, greaterThan(60));
    });

    testWidgets('inside something tappable, the tap goes to the outer one', (
      tester,
    ) async {
      var taps = 0;
      await pumpAt(
        tester,
        page([
          ListRow(
            text: 'Deck',
            onTap: () => taps++,
            trailing: const SizedBox(width: 60, child: ExpandableText(long)),
          ),
        ]),
      );
      await tester.tap(tappable());
      expect(taps, 1);
    });
  });

  group('keyboard', () {
    testWidgets('a button is reached with Tab and used with Enter and Space', (
      tester,
    ) async {
      var presses = 0;
      await pumpAt(
        tester,
        page([const Btn('Off'), Btn('Save', onPressed: () => presses++)]),
      );
      expect(ringAround('Save'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(ringAround('Save'), findsOneWidget);
      expect(ringAround('Off'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      expect(presses, 2);
    });

    testWidgets('holding a key presses a button once', (tester) async {
      var presses = 0;
      await pumpAt(tester, page([Btn('Save', onPressed: () => presses++)]));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
        presses = 0;
        await tester.sendKeyDownEvent(key);
        await tester.sendKeyRepeatEvent(key);
        await tester.sendKeyRepeatEvent(key);
        await tester.sendKeyUpEvent(key);
        expect(presses, 1);
        await tester.sendKeyEvent(key);
        expect(presses, 2);
      }
    });

    testWidgets('every control can be used without a pointer', (tester) async {
      final used = <String>[];
      await pumpAt(
        tester,
        page([
          Seg<int>(
            options: const [(0, 'Day'), (1, 'Week')],
            value: 0,
            onChanged: (v) => used.add('seg $v'),
          ),
          MultiSeg<int>(
            options: const [(0, 'Mon'), (1, 'Tue')],
            values: const {0},
            onChanged: (v) => used.add('multi $v'),
          ),
          CheckBox(
            value: false,
            label: 'Read',
            onChanged: (v) => used.add('box $v'),
          ),
          CheckRow(
            value: true,
            text: 'Walk',
            onChanged: (v) => used.add('row $v'),
          ),
          ListRow(text: 'Deck', onTap: () => used.add('list')),
          TagPill('Exam', onTap: () => used.add('tag')),
          EventChip(
            color: Color(0xff2f7de1),
            text: 'Lecture',
            onTap: () => used.add('event'),
          ),
          const BigNumber(value: '12.8k', exact: '12,840', label: 'due'),
        ]),
      );
      for (var i = 0; i < 10; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
      }
      await tester.pump();
      expect(used, [
        'seg 0',
        'seg 1',
        'multi {}',
        'multi {0, 1}',
        'box true',
        'row false',
        'list',
        'tag',
        'event',
      ]);
      expect(find.text('12,840'), findsOneWidget);
    });
  });

  testWidgets('touch targets are large enough', (tester) async {
    await pumpAt(
      tester,
      page([
        Wrap(
          children: [
            Btn('A', onPressed: () {}),
            Btn('B', onPressed: () {}, small: true),
            IconBtn(Icons.add, label: 'Add', onPressed: () {}),
            CheckBox(value: false, label: 'Read', onChanged: (_) {}),
            Seg<int>(options: const [(0, 'D')], value: 0, onChanged: (_) {}),
            TagPill('T', onTap: () {}),
            EventChip(color: Color(0xff2f7de1), text: 'E', onTap: () {}),
          ],
        ),
        ListRow(text: 'Row', onTap: () {}),
        CheckRow(value: false, text: 'Check', onChanged: (_) {}),
        const TextInput(hint: 'Topic'),
        SelectInput<int>(
          options: const [(0, 'One')],
          value: 0,
          onChanged: (_) {},
        ),
      ]),
    );
    for (final target in find.byType(Pressable).evaluate()) {
      final size = target.size!;
      expect(size.height, greaterThanOrEqualTo(36), reason: '$target');
      expect(size.width, greaterThanOrEqualTo(36), reason: '$target');
    }
    expect(tester.getSize(find.byType(Btn).first).height, 44);
    expect(tester.getSize(find.byType(TextInput)).height, 44);
    expect(tester.getSize(find.byType(SelectInput<int>)).height, 44);
  });

  testWidgets('cut-off text in small chips has a 36 px target', (tester) async {
    await pumpAt(
      tester,
      Center(
        child: SizedBox(
          width: 100,
          height: 60,
          child: Center(
            child: EventChip(color: Color(0xff2f7de1), text: long),
          ),
        ),
      ),
    );
    final chip = tester.getRect(find.byType(EventChip));
    expect(chip.height, lessThan(30));
    await tester.tapAt(chip.center + const Offset(0, 17));
    await tester.pump();
    expect(tester.getRect(find.byType(EventChip)).height, 60);
  });

  group('semantics', () {
    testWidgets('controls say what they are', (tester) async {
      await pumpAt(
        tester,
        page([
          Btn('Save', onPressed: () {}),
          const Btn('Start review'),
          IconBtn(Icons.add, label: 'Add topic', onPressed: () {}),
          CheckBox(value: true, label: 'Read', onChanged: (_) {}),
          CheckRow(value: false, text: 'Walk', onChanged: (_) {}),
          Seg<int>(
            options: const [(0, 'Day'), (1, 'Week')],
            value: 1,
            onChanged: (_) {},
          ),
          const ProgressBar(0.42, label: 'Recall'),
          const Block(title: 'Habits', child: SizedBox()),
          const Field(label: 'Topic', child: TextInput()),
        ]),
      );
      SemanticsData node(String label) =>
          tester.getSemantics(find.bySemanticsLabel(label)).getSemanticsData();
      final save = node('Save').flagsCollection;
      expect(save.isButton, isTrue);
      expect(save.isEnabled, Tristate.isTrue);
      expect(node('Start review').flagsCollection.isEnabled, Tristate.isFalse);
      expect(node('Add topic').flagsCollection.isButton, isTrue);
      expect(node('Read').flagsCollection.isChecked, CheckedState.isTrue);
      expect(node('Walk').flagsCollection.isChecked, CheckedState.isFalse);
      expect(node('Week').flagsCollection.isSelected, Tristate.isTrue);
      expect(node('Day').flagsCollection.isSelected, Tristate.isFalse);
      expect(node('Recall').value, '42%');
      expect(node('Habits').flagsCollection.isHeader, isTrue);
      expect(
        tester.getSemantics(find.byType(EditableText)).getSemanticsData().label,
        contains('Topic'),
      );
    });
  });

  testWidgets('text and numbers that open on tap are buttons', (tester) async {
    await pumpAt(
      tester,
      page([
        const ExpandableText(long),
        const ExpandableText('Short'),
        const BigNumber(value: '12.8k', exact: '12,840', label: 'due'),
        const BigNumber(value: '36', label: 'overdue'),
      ]),
    );
    bool isButton(String label) => tester
        .getSemantics(find.bySemanticsLabel(label))
        .getSemanticsData()
        .flagsCollection
        .isButton;
    expect(isButton(long), isTrue);
    expect(isButton('Short'), isFalse);
    expect(isButton('12,840 due'), isTrue);
    expect(isButton('36 overdue'), isFalse);
  });

  testWidgets('a field caption is read once', (tester) async {
    Future<int> timesRead(Widget input) async {
      await pumpAt(tester, page([Field(label: 'Topic', child: input)]));
      await tester.pump();
      var count = 0;
      void visit(SemanticsNode node) {
        count += 'Topic'.allMatches(node.label).length;
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(tester.getSemantics(find.byType(Overlay).first));
      return count;
    }

    final select = SelectInput<int>(
      options: const [(1, 'Physics')],
      value: 1,
      onChanged: (_) {},
    );
    expect(await timesRead(const TextInput()), 1);
    expect(await timesRead(select), 1);
    expect(await timesRead(Row(children: [Expanded(child: select)])), 1);
    // Options do not read the caption, so it stays readable itself.
    expect(
      await timesRead(
        Seg<int>(options: const [(1, 'Day')], value: 1, onChanged: (_) {}),
      ),
      1,
    );
  });

  testWidgets('an input can look up its caption', (tester) async {
    String? inside, outside;
    await pumpAt(
      tester,
      page([
        Field(
          label: 'Day',
          child: Builder(
            builder: (context) {
              inside = Field.labelOf(context);
              return const SizedBox();
            },
          ),
        ),
        Builder(
          builder: (context) {
            outside = Field.labelOf(context);
            return const SizedBox();
          },
        ),
      ]),
    );
    expect(inside, 'Day');
    expect(outside, isNull);
  });

  testWidgets('a caption is read again when its input is replaced', (
    tester,
  ) async {
    final typing = ValueNotifier(true);
    addTearDown(typing.dispose);
    await pumpAt(
      tester,
      page([
        ValueListenableBuilder(
          valueListenable: typing,
          builder: (_, typing, _) => Field(
            label: 'Topic',
            child: typing ? const TextInput() : const Text('Fixed'),
          ),
        ),
      ]),
    );
    typing.value = false;
    await tester.pump();
    await tester.pump();
    expect(find.bySemanticsLabel(RegExp('Topic')), findsOneWidget);
  });

  testWidgets('BigNumber shows the exact number on tap', (tester) async {
    await pumpAt(
      tester,
      page([const BigNumber(value: '12.8k', exact: '12,840', label: 'due')]),
    );
    await tester.tap(find.text('12.8k'));
    await tester.pump();
    expect(find.text('12,840'), findsOneWidget);
  });

  testWidgets('MoreLine shows only when something is hidden', (tester) async {
    await pumpAt(tester, page([const MoreLine(0)]));
    expect(find.byType(Text), findsNothing);
    await pumpAt(tester, page([const MoreLine(1234)]));
    expect(find.text('+ 1,234 more'), findsOneWidget);
  });

  group('ListRow', () {
    testWidgets('trailing sits beside the text, or below when it is tight', (
      tester,
    ) async {
      const row = ListRow(text: long, trailing: Text('124 days'));
      await pumpAt(tester, page([row]));
      Rect text() => tester.getRect(find.byType(ExpandableText));
      Rect trailing() => tester.getRect(find.text('124 days'));
      expect(trailing().center.dy, moreOrLessEquals(text().center.dy));
      expect(trailing().right, 390);

      await pumpAt(
        tester,
        page([const SizedBox(width: 200, child: row)]),
        size: const Size(200, 600),
        textScale: 1.6,
      );
      expect(trailing().top, greaterThanOrEqualTo(text().bottom));
    });

    testWidgets('a button inside a tappable row keeps its own tap', (
      tester,
    ) async {
      final used = <String>[];
      await pumpAt(
        tester,
        page([
          ListRow(
            text: 'Deck',
            onTap: () => used.add('row'),
            trailing: Btn(
              'Edit',
              small: true,
              onPressed: () => used.add('edit'),
            ),
          ),
        ]),
      );
      await tester.tap(find.text('Edit'));
      await tester.tap(find.text('Deck'));
      expect(used, ['edit', 'row']);
    });
  });

  testWidgets('rows after the first one have a line above them', (
    tester,
  ) async {
    await pumpAt(
      tester,
      page([
        const ListRow(text: 'one'),
        const ListRow(text: 'two'),
        CheckRow(value: false, text: 'three', onChanged: (_) {}),
      ]),
    );
    // A `paints..rect` would only look at the first rectangle drawn.
    final line = paints
      ..something(
        (method, arguments) =>
            method == #drawRect &&
            arguments.first == const Rect.fromLTWH(0, 0, 390, 1),
      );
    Finder row(int i) => find.byType(RowLine).at(i);
    expect(row(0), isNot(line));
    for (final i in [1, 2]) {
      expect(row(i), line);
    }
  });

  testWidgets('row texts start at the same place as their checkbox', (
    tester,
  ) async {
    await pumpAt(
      tester,
      page([
        CheckRow(value: false, text: 'a', onChanged: (_) {}),
        CheckRow(value: false, text: 'b', onChanged: (_) {}, onTap: () {}),
      ]),
    );
    for (final mark in find.byKey(const Key('mark')).evaluate()) {
      final box = mark.renderObject! as RenderBox;
      expect(box.localToGlobal(Offset.zero).dx, 0);
    }
    expect(
      tester.getTopLeft(find.text('a')).dx,
      tester.getTopLeft(find.text('b')).dx,
    );
  });

  testWidgets('page actions go below the title on a phone', (tester) async {
    final header = PageHeader(
      title: 'Today',
      actions: [
        Seg<int>(
          options: const [(0, 'Day'), (1, 'Week'), (2, 'Month')],
          value: 0,
          onChanged: (_) {},
        ),
      ],
    );
    double gap() =>
        tester.getTopLeft(find.text('Day')).dy -
        tester.getBottomLeft(find.text('Today')).dy;
    await pumpAt(tester, page([header]));
    expect(gap(), greaterThan(0));
    await pumpAt(tester, page([header]), size: desktop);
    expect(gap(), lessThan(0));
  });

  group('pasting line breaks', () {
    final controller = TextEditingController();
    tearDownAll(controller.dispose);

    Future<void> show(WidgetTester tester, TextInput input) async {
      pasteboard(tester);
      await pumpAt(tester, page([input]));
      await tester.showKeyboard(find.byType(EditableText));
    }

    Future<void> paste(WidgetTester tester, String text) async {
      await Clipboard.setData(ClipboardData(text: text));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    for (final (name, pasted, result) in [
      ('Unix', 'one\ntwo', 'one two'),
      ('Windows', 'one\r\ntwo', 'one two'),
      ('old Mac', 'one\rtwo', 'one two'),
      ('Unicode', 'one\u2028two\u2029three', 'one two three'),
      ('several', 'one\n\n\ntwo', 'one two'),
      ('at the ends', '\none\n', 'one'),
      ('none', ' one  two ', ' one  two '),
    ]) {
      testWidgets('they become spaces: $name', (tester) async {
        controller.clear();
        final changes = <String>[];
        await show(
          tester,
          TextInput(controller: controller, onChanged: changes.add),
        );
        await paste(tester, pasted);
        expect(controller.text, result);
        expect(changes, [result]);
      });
    }

    testWidgets('it replaces the selection and moves the cursor', (
      tester,
    ) async {
      controller.clear();
      await show(tester, TextInput(controller: controller));
      controller.value = const TextEditingValue(
        text: 'abcd',
        selection: TextSelection(baseOffset: 3, extentOffset: 1),
      );
      await tester.pump();
      await paste(tester, '\nx\ny\n');
      expect(controller.text, 'a x y d');
      expect(controller.selection, const TextSelection.collapsed(offset: 6));
    });

    testWidgets('the menu does the same', (tester) async {
      controller.clear();
      await show(tester, TextInput(controller: controller));
      await Clipboard.setData(const ClipboardData(text: 'one\ntwo'));
      await tester.longPress(find.byType(EditableText));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Paste'));
      await tester.pumpAndSettle();
      expect(controller.text, 'one two');
      expect(find.text('Paste'), findsNothing);
    });

    testWidgets('a longer text box keeps them', (tester) async {
      controller.clear();
      await show(tester, TextInput(controller: controller, maxLines: 3));
      await paste(tester, 'one\ntwo');
      expect(controller.text, 'one\ntwo');
    });
  });

  testWidgets('typed text looks like other text', (tester) async {
    await pumpAt(
      tester,
      page([
        const TextInput(initialValue: 'Physics'),
        SelectInput<int>(
          options: const [(1, 'Physics')],
          value: 1,
          onChanged: (_) {},
        ),
      ]),
    );
    final typed = tester.widget<EditableText>(find.byType(EditableText));
    expect(typed.style.letterSpacing, 0);
    expect(
      tester.getTopLeft(find.byType(EditableText)).dx,
      moreOrLessEquals(tester.getTopLeft(find.text('Physics').last).dx),
    );
  });

  testWidgets('CheckRow can open its item apart from being checked', (
    tester,
  ) async {
    final used = <String>[];
    await pumpAt(
      tester,
      page([
        CheckRow(
          value: false,
          text: 'Essay',
          onChanged: (v) => used.add('check $v'),
          onTap: () => used.add('open'),
        ),
      ]),
    );
    await tester.tap(find.text('Essay'));
    await tester.tap(find.byType(CheckBox));
    expect(used, ['open', 'check true']);
  });

  group('TwoCol', () {
    const cols = TwoCol(
      first: Block(child: SizedBox(height: 50, child: Text('one'))),
      second: Block(child: SizedBox(height: 200, child: Text('two'))),
    );

    testWidgets('is side by side with equal heights on a computer', (
      tester,
    ) async {
      await pumpAt(tester, page([cols]), size: desktop);
      final a = tester.getRect(find.byType(Block).first);
      final b = tester.getRect(find.byType(Block).last);
      expect(a.top, b.top);
      expect(a.height, b.height);
      expect(b.left - a.right, 16);
      expect(b.width / a.width, moreOrLessEquals(1.4));
    });

    testWidgets('stacks from tablet width down', (tester) async {
      await pumpAt(tester, page([cols]), size: tablet);
      expect(
        tester.getRect(find.text('two')).top,
        greaterThan(tester.getRect(find.text('one')).bottom),
      );
    });

    testWidgets('can put the second one on top', (tester) async {
      await pumpAt(
        tester,
        page([
          const TwoCol(
            first: Text('one'),
            second: Text('two'),
            firstOnTopWhenNarrow: false,
          ),
        ]),
      );
      expect(
        tester.getRect(find.text('two')).bottom,
        lessThan(tester.getRect(find.text('one')).top),
      );
    });

    testWidgets('keeps typed text when the window is resized', (tester) async {
      await pumpAt(
        tester,
        page([const TwoCol(first: TextInput(), second: Text('two'))]),
        size: desktop,
      );
      await tester.enterText(find.byType(EditableText), 'draft');
      tester.view.physicalSize = phone;
      await tester.pump();
      expect(find.text('draft'), findsOneWidget);
    });
  });

  testWidgets('SelectInput picks from a list', (tester) async {
    int? picked;
    await pumpAt(
      tester,
      page([
        Field(
          label: 'Subject',
          child: SelectInput<int>(
            options: const [(1, 'Physics'), (2, 'French')],
            value: 1,
            onChanged: (v) => picked = v,
          ),
        ),
      ]),
    );
    await tester.tap(find.text('Physics'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('French'));
    await tester.pumpAndSettle();
    expect(picked, 2);
    expect(find.text('French'), findsNothing);
  });

  testWidgets('SelectInput calls the callback it has when the list closes', (
    tester,
  ) async {
    final used = <String>[];
    final name = ValueNotifier('old');
    addTearDown(name.dispose);
    await pumpAt(
      tester,
      page([
        ValueListenableBuilder(
          valueListenable: name,
          builder: (_, name, _) => SelectInput<int>(
            options: const [(1, 'Physics'), (2, 'French')],
            value: 1,
            onChanged: (v) => used.add('$name $v'),
          ),
        ),
      ]),
    );
    await tester.tap(find.text('Physics'));
    await tester.pumpAndSettle();
    name.value = 'new';
    await tester.pump();
    await tester.tap(find.text('French'));
    await tester.pumpAndSettle();
    expect(used, ['new 2']);
  });

  testWidgets('components use the style', (tester) async {
    await pumpAt(
      tester,
      page([const Block(title: 'Habits', child: Text('body'))]),
      style: StyleId.brutalist,
    );
    final context = tester.element(find.text('body'));
    final style = DefaultTextStyle.of(context).style;
    expect(style.fontFamily, BorrdTheme.of(context).bodyFont);
    expect(style.color, BorrdTheme.of(context).ink);
  });
}

/// The focus ring that is showing around the control with this text.
Finder ringAround(String text) => find.ancestor(
  of: find.text(text),
  matching: find.byWidgetPredicate((w) => w is FocusRing && w.visible),
);

/// A clipboard for this test, as tests have none.
void pasteboard(WidgetTester tester) {
  String? text;
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    switch (call.method) {
      case 'Clipboard.setData':
        text = (call.arguments as Map)['text'] as String?;
      case 'Clipboard.getData':
        return {'text': text};
      case 'Clipboard.hasStrings':
        return {'value': text != null};
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
}
