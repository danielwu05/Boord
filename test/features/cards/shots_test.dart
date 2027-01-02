import 'dart:io';
import 'dart:ui' as ui;

import 'package:borrd/data/models.dart';
import 'package:borrd/features/cards/cards_page.dart';
import 'package:borrd/features/review/review_page.dart';
import 'package:borrd/features/review/today_blocks.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../review/support.dart';

/// Draws the pages to `build/shots/task-8` when SHOTS is set.
void main() {
  final skip = Platform.environment['SHOTS'] == null;

  const sizes = {
    'phone': Size(390, 844),
    'tablet': Size(820, 1180),
    'desktop': Size(1366, 768),
  };

  late World world;
  late Topic entropy;

  setUp(() {
    world = World();
    final tags = [
      for (final (i, name) in ['Exam', 'Physics', 'Languages'].indexed)
        world.save(Tag(id: '', name: name, color: Tag.firstTagColors[i])).id,
    ];
    entropy = world.topic(
      'Laws of thermodynamics',
      notes:
          'Energy is conserved. The entropy of an isolated system never '
          'decreases. It reaches zero at absolute zero.',
    );
    world.reviewed(entropy, daysAgo: 30);
    final french = world.topic('French irregular verbs');
    world.reviewed(french, daysAgo: 12);
    world.reviewed(world.topic('Cell structure'), daysAgo: 20);
    for (final (front, back) in [
      (
        'What does the second law of thermodynamics say?',
        'Entropy of an isolated system never decreases.',
      ),
      ('What is an adiabatic process?', 'One without heat exchange.'),
      ('Unit of entropy?', 'Joule per kelvin'),
    ]) {
      final card = world.card(
        entropy,
        front,
        back: back,
        tags: tags.take(2).toList(),
      );
      world.reviewed(card, daysAgo: 9);
    }
    for (final verb in ['être', 'avoir', 'aller']) {
      world.card(french, '$verb, passé simple', tags: [tags[2]]);
    }
    world.settings((s) => s.copyWith(dailyCap: 6));
  });

  Future<void> none(WidgetTester tester) async {}

  final shots =
      <String, (Widget Function(), Future<void> Function(WidgetTester))>{
        'cards': (() => onPage(const CardsPage()), none),
        'deck': (() => onPage(const CardsPage(), args: entropy), none),
        'editor': (
          () => onPage(const CardsPage(), args: entropy),
          (t) => t.choose('Add card'),
        ),
        'unsaved': (
          () => onPage(const CardsPage(), args: entropy),
          (t) async {
            world.disk.failsCommits = false;
            world.store.setDeviceValue(
              'cards.drafts',
              '{"":{"front":"What is enthalpy?","back":"Heat content",'
                  '"newTag":"Chapter 2"}}',
            );
            await t.pumpWidget(const SizedBox());
            await pumpAt(
              t,
              onPage(const CardsPage(), args: entropy),
              size: t.view.physicalSize,
            );
            await t.pumpAndSettle();
            await t.choose('Add card');
            world.disk.failsCommits = true;
            await t.choose('Save');
          },
        ),
        'review': (() => onPage(const ReviewPage()), none),
        'not used': (
          () => onPage(const ReviewPage(), args: [entropy]),
          (t) async {
            await t.choose('Write it down');
            await t.enterText(find.byType(EditableText), 'Entropy grows.');
            world.disk.failsDeviceValues = true;
            await t.choose('Just rate it');
            world.disk.failsDeviceValues = false;
          },
        ),
        'question': (
          () => onPage(const ReviewPage(), args: ItemKind.card),
          none,
        ),
        'writing': (() => onPage(const ReviewPage(), args: [entropy]), none),
        'answer': (
          () => onPage(const ReviewPage(), args: ItemKind.card),
          (t) => t.choose('Show answer'),
        ),
        'done': (
          () => onPage(const ReviewPage(), args: ItemKind.card),
          (t) async {
            while (find.text('Show answer').evaluate().isNotEmpty) {
              await t.choose('Show answer');
              await t.choose('Good');
            }
          },
        ),
        'compare': (
          () => onPage(const ReviewPage(), args: [entropy]),
          (t) async {
            await t.choose('Write it down');
            await t.enterText(
              find.byType(EditableText),
              'Energy stays the same.\nEntropy grows.',
            );
            await t.choose('Compare with my notes');
          },
        ),
        'today': (
          () => onPage(
            const Column(spacing: 16, children: [ReviewBlock(), RecapBlock()]),
          ),
          none,
        ),
      };

  for (final MapEntry(key: name, value: (page, steps)) in shots.entries) {
    testWidgets(name, skip: skip, (tester) async {
      for (final MapEntry(key: sizeName, value: size) in sizes.entries) {
        for (final brightness in Brightness.values) {
          await pumpAt(tester, page(), size: size, brightness: brightness);
          await tester.pumpAndSettle();
          await steps(tester);
          await tester.pumpAndSettle();
          final view = tester.renderObject(find.byType(WidgetsApp));
          var node = view;
          while (!node.isRepaintBoundary) {
            node = node.parent!;
          }
          await tester.runAsync(() async {
            final layer = node.debugLayer! as OffsetLayer;
            final image = await layer.toImage(Offset.zero & size);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            File('build/shots/task-8/$name-$sizeName-${brightness.name}.png')
              ..createSync(recursive: true)
              ..writeAsBytesSync(bytes!.buffer.asUint8List());
          });
        }
      }
    });
  }
}
