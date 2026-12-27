import 'dart:io';
import 'dart:ui' as ui;

import 'package:borrd/theme/styles.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump.dart';

/// Every component on one page. `GALLERY=1 flutter test
/// test/ui/gallery_test.dart` also draws it to build/gallery, to look at.
void main() {
  testWidgets('the gallery fits everywhere', (tester) async {
    await expectNoOverflowEverywhere(tester, (_) => const _Gallery());
  });

  final draw = Platform.environment.containsKey('GALLERY');
  const looks = [
    (StyleId.classic, Brightness.light),
    (StyleId.classic, Brightness.dark),
    (StyleId.brutalist, Brightness.light),
  ];
  for (final (style, brightness) in looks) {
    for (final (name, size, scale) in [
      ('phone', const Size(390, 2700), 1.0),
      ('phone-160', const Size(390, 4600), 1.6),
      ('desktop', const Size(1366, 1300), 1.0),
    ]) {
      final file = '${style.name}-${brightness.name}-$name';
      testWidgets(file, skip: !draw, (tester) async {
        await pumpAt(
          tester,
          const _Gallery(),
          size: size,
          textScale: scale,
          style: style,
          brightness: brightness,
        );
        // Puts the focus ring on the first control.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        await _save(tester, file);
      });
      testWidgets('$file dialog', skip: !draw, (tester) async {
        await pumpAt(
          tester,
          Builder(
            builder: (context) => Center(
              child: Btn('Open', onPressed: () => _openDialog(context)),
            ),
          ),
          size: size.width == 390 ? phone : desktop,
          textScale: scale,
          style: style,
          brightness: brightness,
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await _save(tester, '$file-dialog');
      });
    }
  }
}

Future<void> _save(WidgetTester tester, String name) async {
  final view = tester.binding.renderViews.single;
  await tester.runAsync(() async {
    final image = await (view.debugLayer! as OffsetLayer).toImage(
      Offset.zero & view.size,
    );
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('build/gallery/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void _openDialog(BuildContext context) => showBorrdDialog<void>(
  context,
  title: 'New topic',
  builder: (_) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Field(
        label: 'Name',
        child: TextInput(hint: 'Thermodynamics'),
      ),
      Field(
        label: 'Subject',
        child: SelectInput<int>(
          options: const [(1, 'Physics')],
          value: 1,
          onChanged: (_) {},
        ),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: Btn('Save', primary: true, onPressed: () {}),
      ),
    ],
  ),
);

const _green = Color(0xff2f9e6e);

class _Gallery extends StatelessWidget {
  const _Gallery();

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Calendar',
          sub: 'Saturday, 26 December',
          actions: [
            Seg<int>(
              options: const [(0, 'Day'), (1, 'Week'), (2, 'Month')],
              value: 1,
              onChanged: (_) {},
            ),
            IconBtn(
              Icons.chevron_left,
              label: 'Previous week',
              onPressed: () {},
            ),
            Btn('New event', icon: Icons.add, primary: true, onPressed: () {}),
          ],
        ),
        TwoCol(
          first: Block(
            title: 'Review queue',
            trailing: const Text('5 topics'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Wrap(
                  spacing: 18,
                  children: [
                    BigNumber(
                      value: '12.8k',
                      exact: '12,840',
                      label: 'due today',
                      accent: true,
                    ),
                    BigNumber(value: '36', label: 'overdue'),
                  ],
                ),
                const SizedBox(height: 12),
                const Column(
                  children: [
                    ListRow(
                      text: 'Entropy and the second law of thermodynamics',
                      trailing: _Recall(0.82),
                    ),
                    ListRow(text: 'French verbs', trailing: _Recall(0.41)),
                    ListRow(
                      leading: Text('18:00'),
                      text: 'Review session',
                      sub: '12 items, about 20 minutes',
                      trailing: ChipLabel('auto', accent: true),
                    ),
                  ],
                ),
                const MoreLine(1234),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Btn('Start review', primary: true, onPressed: () {}),
                    const Btn('Start review', primary: true),
                    Btn('Log a session', small: true, onPressed: () {}),
                    const Btn('Disabled'),
                  ],
                ),
              ],
            ),
          ),
          second: Block(
            title: 'Tasks and a title that is much too long for a phone screen',
            trailing: Btn('Edit', small: true, onPressed: () {}),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CheckRow(
                  value: true,
                  strike: true,
                  text: 'Hand in the lab report',
                  onChanged: (_) {},
                  trailing: const ChipLabel('Exam', dotColor: _green),
                ),
                CheckRow(
                  value: false,
                  text: 'Read chapter 9 and write down what is still unclear',
                  sub: 'Due tomorrow',
                  onChanged: (_) {},
                  onTap: () {},
                  trailing: const ChipLabel('in 3 d'),
                ),
                ListRow(
                  text: 'Physics',
                  onTap: () {},
                  trailing: const Text('124 cards'),
                ),
                const Empty('No exams or deadlines coming up.'),
                const SizedBox(height: 8),
                const ProgressBar(0.6, accent: true, label: 'Cards done'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TagPill('Exam', count: 124, selected: true, onTap: () {}),
                    TagPill(
                      'Chapter 3',
                      count: 48,
                      dotColor: _green,
                      onTap: () {},
                    ),
                    TagPill('New tag', dashed: true, onTap: () {}),
                  ],
                ),
                const SizedBox(height: 12),
                const Block(title: 'Inside', child: Text('No shadow here.')),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        TwoCol(
          first: Block(
            title: 'Log a session',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Field(
                  label: 'Topic',
                  child: TextInput(hint: 'What did you study?'),
                ),
                Field(
                  label: 'Subject',
                  child: SelectInput<int>(
                    options: const [(1, 'Physics')],
                    value: 1,
                    onChanged: (_) {},
                  ),
                ),
                Field(
                  label: 'How did it go?',
                  child: Seg<int>(
                    options: const [(0, 'Hard'), (1, 'Good'), (2, 'Easy')],
                    value: 1,
                    onChanged: (_) {},
                  ),
                ),
                Field(
                  label: 'Days',
                  child: MultiSeg<int>(
                    options: const [
                      (0, 'Mon'),
                      (1, 'Tue'),
                      (2, 'Wed'),
                      (3, 'Thu'),
                      (4, 'Fri'),
                    ],
                    values: const {0, 2},
                    onChanged: (_) {},
                  ),
                ),
                const Field(
                  label: 'Notes',
                  child: TextInput(
                    initialValue: 'Heat always flows to the colder side.',
                    maxLines: 3,
                  ),
                ),
              ],
            ),
          ),
          second: Block(
            title: 'Monday',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                const SizedBox(
                  width: 150,
                  child: EventChip(
                    color: Color(0xff2f7de1),
                    text: '08:00 Thermodynamics lecture',
                  ),
                ),
                const EventChip(color: Color(0xff2f7de1), text: 'Reviews 12'),
                EventChip(
                  color: Color(0xff2f7de1),
                  text: '14:00 Study group',
                  onTap: () {},
                ),
                const Row(spacing: 12, children: [BorrdLogo()]),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _Recall extends StatelessWidget {
  const _Recall(this.value);

  final double value;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 10,
    children: [
      ProgressBar(value, width: 90, label: 'Recall'),
      Text('${(value * 100).round()}%'),
    ],
  );
}
