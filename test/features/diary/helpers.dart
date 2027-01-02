import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/commit.dart';
import 'package:borrd/data/record.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/diary/diary_page.dart';
import 'package:borrd/shell/nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final today = Day(2026, 12, 26);
final entryField = find.byType(EditableText);

/// The diary page, scrolled as in the shell.
Widget diaryPage([Object? args]) => VisitScope(
  visit: Visit('diary', args),
  child: const SingleChildScrollView(
    padding: EdgeInsets.all(14),
    child: DiaryPage(),
  ),
);

ProviderContainer containerOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Navigator)));

String shownText(WidgetTester tester) =>
    tester.widget<EditableText>(entryField).controller.text;

/// The committed text, which leaves out what is only in the journal.
String? committed(Store store, [Day? day]) =>
    store.get('diary', 'diary:${day ?? today}')?.fields['text'] as String?;

void writeEntry(Store store, String text, {Day? day, int? mood}) =>
    store.commit('test', [
      Change.set('diary', 'diary:${day ?? today}', {
        'day': '${day ?? today}',
        'text': text,
        'mood': ?mood,
      }),
    ]);

/// A second device that knows everything in [store].
Store otherDevice(Store store, Clock clock) {
  final other = Store.memory(clock: clock, device: 'other-device-beef')
    ..applyRemote(store.commitsSince({}));
  addTearDown(other.close);
  return other;
}

void sync(Store from, Store to) => to.applyRemote(from.commitsSince({}));

/// A store whose writes can be made to fail.
class FailingStore implements Store {
  FailingStore(this.inner);

  final Store inner;

  /// What no test here needs, such as syncing.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  bool failing = false;

  /// Only commits fail, not the values of this device.
  bool failingCommits = false;

  void _check() {
    if (failing) throw StateError('disk full');
  }

  @override
  Commit? commit(String message, List<Change> changes) {
    _check();
    if (failingCommits) throw StateError('disk full');
    return inner.commit(message, changes);
  }

  @override
  void setDeviceValue(String key, String? value) {
    _check();
    inner.setDeviceValue(key, value);
  }

  @override
  String get device => inner.device;
  @override
  Stream<Set<String>> get changes => inner.changes;
  @override
  int get synchronous => 2;
  @override
  List<Record> all(String type) => inner.all(type);
  @override
  Record? get(String type, String id) => inner.get(type, id);
  @override
  List<Commit> history({
    int limit = 100,
    int offset = 0,
    String? type,
    String? id,
  }) => inner.history(limit: limit, offset: offset, type: type, id: id);
  @override
  void applyRemote(List<Commit> commits) => inner.applyRemote(commits);
  @override
  List<Commit> commitsSince(Set<String> knownIds) =>
      inner.commitsSince(knownIds);
  @override
  List<FieldConflict> conflicts() => inner.conflicts();
  @override
  void restore(String commitId) => inner.restore(commitId);
  @override
  void rebuild() => inner.rebuild();
  @override
  String? deviceValue(String key) => inner.deviceValue(key);
  @override
  void close() => inner.close();
}
