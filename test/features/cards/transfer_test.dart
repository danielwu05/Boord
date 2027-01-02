import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:borrd/data/card_files/card_file.dart';
import 'package:borrd/data/card_files/card_import.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/platform/files.dart';
import 'package:borrd/shell/lock_providers.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../../helpers/shell.dart';
import '../review/support.dart';

void main() {
  late World world;
  late FakeFiles files;

  setUp(() {
    world = World();
    files = FakeFiles();
  });

  List<Flashcard> cards() => world.repos.of(RecordTypes.flashcard).all();
  List<Topic> topics() => world.repos.of(RecordTypes.topic).all();
  List<Tag> tags() => world.repos.of(RecordTypes.tag).all();
  List<Review> reviews() => world.repos.of(RecordTypes.review).all();

  CardImport import(
    List<FileCard> cards, {
    SameCard same = SameCard.skip,
    String? topicId,
    bool withReviews = true,
  }) => importCards(
    world.repos,
    cards,
    same: same,
    topicId: topicId,
    withReviews: withReviews,
    fallbackTopic: 'File',
    message: 'm',
    nextColor: (_) => 1,
  );

  final review = (at: DateTime.utc(2026, 1, 2), grade: 3);

  test('cards find their topics and tags by name', () {
    world.repos.commit('m', (batch) {
      batch
        ..save(const Topic(id: 't', name: 'Biology'))
        ..save(const Tag(id: 'g', name: 'Exam'));
    });
    final done = import([
      FileCard(
        topic: 'biology',
        front: 'a',
        back: 'b',
        tags: const ['exam', 'new'],
        reviews: [review],
      ),
      const FileCard(front: 'c', back: 'd'),
      const FileCard(front: 'c', back: 'd'),
    ]);
    expect((done.added, done.skipped), (2, 1));
    expect({for (final t in topics()) t.name}, {'Biology', 'File'});
    expect({for (final t in tags()) t.name}, {'Exam', 'new'});
    final first = cards().firstWhere((c) => c.front == 'a');
    expect(first.topicId, 't');
    expect(first.tags.first, 'g');
    expect(reviews().single.itemId, first.id);

    undoImport(world.repos, done, message: 'm');
    expect(cards(), isEmpty);
    expect(topics().single.id, 't');
    expect(tags().single.id, 'g');
  });

  test('a card that is there is skipped, updated or added again', () {
    import(const [
      FileCard(front: 'a', back: '1', tags: ['x']),
    ]);
    const again = [
      FileCard(front: 'a', back: '2', tags: ['y']),
    ];
    expect(import(again).skipped, 1);
    expect(cards().single.back, '1');
    expect(import(again, same: SameCard.update).updated, 1);
    expect(cards().single.back, '2');
    expect(cards().single.tags, hasLength(2));
    import(again, same: SameCard.keepBoth);
    expect(cards(), hasLength(2));
  });

  test('ten thousand cards take little time', () {
    final watch = Stopwatch()..start();
    import([
      for (var i = 0; i < 10000; i++)
        FileCard(front: 'q$i', back: 'a$i', reviews: [review]),
    ]);
    expect(cards(), hasLength(10000));
    printOnFailure('${watch.elapsed}');
    expect(watch.elapsed, lessThan(const Duration(seconds: 20)));
  });

  Future<void> open(WidgetTester tester) async {
    await pumpAt(
      tester,
      appPage('cards'),
      overrides: [filesProvider.overrideWithValue(files)],
    );
    await tester.pumpAndSettle();
  }

  /// For work in another isolate.
  Future<void> wait(WidgetTester tester, Finder until) async {
    for (var i = 0; i < 100 && until.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(until, findsOneWidget);
  }

  testWidgets('an Anki package can be imported, and that undone', (
    tester,
  ) async {
    files.nextPick = PickedFile(
      'new.apkg',
      File('test/data/card_files/anki/new.apkg').readAsBytesSync(),
    );
    await open(tester);
    expect(find.text('Export'), findsNothing);
    await tester.choose('Import');
    await tester.pumpAndSettle();
    await tester.choose('Choose a file');
    await wait(tester, find.text('Import 26 cards'));
    await tester.choose('Import 26 cards');
    await tester.pumpAndSettle();
    expect(find.text('26 cards added'), findsOneWidget);
    expect(find.text('Biology / Cells'), findsOneWidget);
    expect(cards(), hasLength(26));
    expect(reviews(), isNotEmpty);
    await tester.choose('Undo');
    await tester.pumpAndSettle();
    expect(cards(), isEmpty);
  });

  testWidgets('a wrong file says so', (tester) async {
    files.nextPick = PickedFile('x.png', Uint8List.fromList([1, 0, 0, 0, 2]));
    await open(tester);
    await tester.choose('Import');
    await tester.pumpAndSettle();
    await tester.choose('Choose a file');
    await wait(tester, find.text('borrd cannot read this kind of file.'));
  });

  testWidgets('cards can be exported', (tester) async {
    import(const [FileCard(topic: 'A/B', front: 'été', back: 'summer')]);
    await open(tester);
    await tester.choose('Export');
    await tester.pumpAndSettle();
    await tester.choose('CSV');
    await tester.pumpAndSettle();
    await tester.choose('Export 1 card');
    await wait(tester, find.textContaining('Saved.'));
    expect(
      utf8.decode(files.saved['borrd cards.csv']!),
      contains('été,summer,A/B,'),
    );
  });

  testWidgets('both dialogs fit everywhere', (tester) async {
    import(const [
      FileCard(topic: 'Topic', front: 'a', back: 'b', tags: ['one', 'two']),
    ]);
    for (final name in ['Import', 'Export']) {
      await expectNoOverflowEverywhere(
        tester,
        (_) => appPage('cards'),
        after: () async {
          await tester.choose(name);
          await tester.pumpAndSettle();
        },
      );
    }
  });
}
