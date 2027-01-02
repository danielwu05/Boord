import 'dart:io';
import 'dart:ui' as ui;

import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/shell/nav.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import '../diary/helpers.dart' show FailingStore, sync;

/// The Saturday that tests take place on.
final testDay = Day.of(testTime);

/// A store for the test, used by every later `pumpAt`.
class TestData {
  TestData([DateTime? now]) : clock = FakeClock(now ?? testTime) {
    store = Store.memory(clock: clock);
    repos = Repos(store, clock: clock);
    addTearDown(() {
      repos.dispose();
      store.close();
    });
    useStore(failing, clock: clock);
  }

  final FakeClock clock;
  late final Store store;
  late final Repos repos;

  /// What the app writes to, so that its writes can be made to fail.
  late final failing = FailingStore(store);

  /// Another device that changes the notes of [event] without knowing of the
  /// notes written [here].
  void conflict(CalEvent event, {required String here, required String there}) {
    final other = Store.memory(clock: clock, device: 'b');
    sync(store, other);
    store.commit('here', [
      Change.set('event', event.id, {'notes': here}),
    ]);
    other.commit('there', [
      Change.set('event', event.id, {'notes': there}),
    ]);
    sync(other, store);
    other.close();
  }

  T save<T extends Model>(T item) =>
      repos.commit('test', (batch) => batch.save(item));

  /// The id of a new tag.
  String tag(String name, [int color = 0x2f7de1]) =>
      save(Tag(id: '', name: name, color: color)).id;

  CalEvent event(
    String title,
    DateTime start,
    DateTime end, {
    List<String> tags = const [],
    String notes = '',
  }) => save(
    CalEvent(
      id: '',
      title: title,
      start: start.toUtc(),
      end: end.toUtc(),
      tags: tags,
      notes: notes,
    ),
  );

  ScheduleBlock block(
    String name,
    int day,
    int hour, {
    int length = 1,
    List<String> tags = const [],
    BlockReviews reviews = BlockReviews.none,
  }) => save(
    ScheduleBlock(
      id: '',
      name: name,
      day: day,
      hour: hour,
      length: length,
      tags: tags,
      reviews: reviews,
    ),
  );

  /// New cards about a new topic.
  Topic cards(String topic, int count) {
    final saved = save(Topic(id: '', name: topic));
    for (var i = 0; i < count; i++) {
      save(Flashcard(id: '', topicId: saved.id, front: '$i', back: 'b'));
    }
    return saved;
  }

  List<CalEvent> get events => repos.of(RecordTypes.calEvent).all();
  List<ScheduleBlock> get blocks => repos.of(RecordTypes.scheduleBlock).all();

  /// What the history shows, newest first.
  List<String> get messages => [
    for (final commit in store.history(limit: -1)) commit.message,
  ];
}

/// [page] as the shell shows it, opened with [args].
Widget inShell(Widget page, {Object? args}) => VisitScope(
  visit: Visit('calendar', args),
  child: SingleChildScrollView(padding: const EdgeInsets.all(14), child: page),
);

ProviderContainer containerOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(VisitScope).first));

/// Where the app was sent to last.
Visit visitOf(WidgetTester tester) => containerOf(tester).read(navProvider);

/// Scrolls to [finder] and taps it.
Future<void> press(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

/// The text box in the field with this caption.
Finder input(String label) =>
    find.byWidgetPredicate((w) => w is EditableText).hitTestableIn(label);

extension on Finder {
  Finder hitTestableIn(String label) => find.descendant(
    of: find
        .ancestor(of: find.text(label), matching: find.byType(Column))
        .first,
    matching: this,
  );
}

/// Draws what is on screen to build/shots, when SHOTS is set.
Future<void> shot(WidgetTester tester, String name) async {
  if (!Platform.environment.containsKey('SHOTS')) return;
  final view = tester.binding.renderViews.single;
  await tester.runAsync(() async {
    final image = await (view.debugLayer! as OffsetLayer).toImage(
      Offset.zero & view.size,
    );
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('build/shots/task-7/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}
