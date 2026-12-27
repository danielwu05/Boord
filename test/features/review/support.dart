import 'package:borrd/core/clock.dart';
import 'package:borrd/data/commit.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/shell/nav.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';

/// A store with a clock, filled through the same repositories as the app.
class World {
  World() {
    store = Store.memory(clock: clock);
    repos = Repos(store, clock: clock);
    addTearDown(() {
      repos.dispose();
      store.close();
    });
    useStore(disk, clock: clock);
  }

  final clock = FakeClock(testTime);
  late final Store store;

  /// [store] as the app sees it.
  late final disk = FailingStore(store);
  late final Repos repos;

  T save<T extends Model>(T item) =>
      repos.commit('Test', (batch) => batch.save(item));

  Topic topic(String name, {String notes = ''}) =>
      save(Topic(id: '', name: name, notes: notes));

  Flashcard card(
    Topic topic,
    String front, {
    String? back,
    List<String> tags = const [],
  }) => save(
    Flashcard(
      id: '',
      topicId: topic.id,
      front: front,
      back: back ?? 'Answer to $front',
      tags: tags,
    ),
  );

  /// A review [daysAgo], at 18:00.
  Review reviewed(
    Model item, {
    required int daysAgo,
    int grade = 3,
    ReviewMethod? method,
  }) {
    final kind = item is Topic ? ItemKind.topic : ItemKind.card;
    final day = clock.now().subtract(Duration(days: daysAgo));
    return save(
      Review(
        id: '',
        itemId: item.id,
        kind: kind,
        grade: grade,
        at: DateTime(day.year, day.month, day.day, 18),
        method:
            method ??
            (kind == ItemKind.topic ? ReviewMethod.session : ReviewMethod.card),
      ),
    );
  }

  void settings(Settings Function(Settings) change) =>
      save(change(const Settings()));

  /// The reviews saved since the clock's day began.
  List<Review> get graded => [
    for (final review in repos.of(RecordTypes.review).all())
      if (!review.at.isBefore(
        DateTime(testTime.year, testTime.month, testTime.day),
      ))
        review,
  ];
}

/// A store whose writes can be made to fail.
class FailingStore implements Store {
  FailingStore(this.inner);

  final Store inner;
  bool failsCommits = false, failsDeviceValues = false;

  @override
  Commit? commit(String message, List<Change> changes) {
    if (failsCommits) throw StateError('disk full');
    return inner.commit(message, changes);
  }

  @override
  void setDeviceValue(String key, String? value) {
    if (failsDeviceValues) throw StateError('disk full');
    inner.setDeviceValue(key, value);
  }

  @override
  String? deviceValue(String key) => inner.deviceValue(key);
  @override
  String get device => inner.device;
  @override
  Stream<Set<String>> get changes => inner.changes;
  @override
  List<Record> all(String type) => inner.all(type);
  @override
  Record? get(String type, String id) => inner.get(type, id);
  @override
  List<FieldConflict> conflicts() => inner.conflicts();

  /// The app needs no more of it here.
  @override
  Object? noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Expects [text] to be there and to be read out when it appears.
void expectAnnounced(WidgetTester tester, Pattern text) => expect(
  find.ancestor(
    of: find.textContaining(text),
    matching: find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.liveRegion == true,
    ),
  ),
  findsWidgets,
);

/// As the shell shows a page: scrolling, with what `goTo` gave.
Widget onPage(Widget page, {Object? args}) => VisitScope(
  visit: Visit('review', args),
  child: SingleChildScrollView(padding: const EdgeInsets.all(14), child: page),
);

/// Where the last `goTo` led.
Visit visitOf(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(Navigator).first),
  listen: false,
).read(navProvider);

extension Steps on WidgetTester {
  /// Taps after the time in which a second tap counts as a double tap.
  Future<void> choose(String text) async {
    await pump(const Duration(milliseconds: 400));
    final target = find.text(text);
    await ensureVisible(target);
    await pump();
    await tap(target);
    await pump();
    await pump(const Duration(milliseconds: 400));
  }
}
