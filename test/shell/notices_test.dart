import 'package:borrd/core/clock.dart';
import 'package:borrd/core/day.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/platform/system_notices.dart';
import 'package:borrd/shell/lock_providers.dart';
import 'package:borrd/shell/module.dart';
import 'package:borrd/shell/notices.dart';
import 'package:borrd/shell/notices_dialog.dart';
import 'package:borrd/shell/registry.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/filled_store.dart';
import '../helpers/lock.dart';
import '../helpers/pump.dart';

void main() {
  late FakeClock clock;
  late Store store;
  late Repos repos;
  late FakeNotices system;
  late ProviderContainer app;

  setUp(() async {
    clock = FakeClock(DateTime(2026, 12, 26, 10));
    store = Store.memory(clock: clock);
    addTearDown(store.close);
    repos = Repos(store, clock: clock);
    system = FakeNotices();
    final fake = FakeSystem(clock);
    app = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(store),
        clockProvider.overrideWithValue(clock),
        systemNoticesProvider.overrideWithValue(system),
        ...fake.overrides(),
      ],
    );
    addTearDown(app.dispose);
    await app.read(lockProvider).load();
  });

  List<Notice> now() {
    app.invalidate(currentNoticesProvider);
    return app.read(currentNoticesProvider);
  }

  void event(String id, DateTime start) => repos
      .of(RecordTypes.calEvent)
      .save(
        CalEvent(
          id: id,
          title: 'Lab $id',
          start: start,
          end: start.add(const Duration(hours: 1)),
        ),
        message: 'e',
      );

  void habit() => repos
      .of(RecordTypes.habit)
      .save(
        const Habit(id: 'h', name: 'Read'),
        message: 'h',
      );

  testWidgets('an event shows 10 minutes before, until it ends', (t) async {
    event('a', DateTime(2026, 12, 26, 11));
    clock.current = DateTime(2026, 12, 26, 10, 49);
    expect(now(), isEmpty);
    clock.current = DateTime(2026, 12, 26, 10, 50);
    expect(now().single.title, 'Lab a');
    clock.current = DateTime(2026, 12, 26, 12);
    expect(now(), isEmpty);
    app.dispose();
  });

  testWidgets('a bill is announced in the morning of each date', (t) async {
    repos
        .of(RecordTypes.calEvent)
        .save(
          CalEvent(
            id: 'b',
            title: 'Rent',
            start: DateTime(2026, 10, 26).toUtc(),
            end: DateTime(2026, 10, 27).toUtc(),
            repeat: const EventRepeat(RepeatUnit.month),
          ),
          message: 'b',
        );
    clock.current = DateTime(2026, 12, 26, 8, 59);
    expect(now(), isEmpty);
    clock.current = DateTime(2026, 12, 26, 9);
    expect(now().single.title, 'Rent');
    expect(now().single.text, 'Today');
    app.dispose();
  });

  testWidgets('a reminder appears by itself when it is time', (t) async {
    event('a', DateTime(2026, 12, 26, 10, 12));
    app.listen(currentNoticesProvider, (_, _) {});
    expect(app.read(currentNoticesProvider), isEmpty);
    clock.advance(const Duration(minutes: 2, seconds: 1));
    await t.pump(const Duration(minutes: 2, seconds: 1));
    expect(app.read(currentNoticesProvider), hasLength(1));
    app.dispose();
  });

  testWidgets('habits stop once all are ticked, and can wait', (t) async {
    habit();
    clock.current = DateTime(2026, 12, 26, 20, 1);
    final notice = now().single;
    expect(notice.text, 'Read');
    final hidden = app.read(hiddenNoticesProvider.notifier);
    hidden.hide(notice, const Duration(hours: 1));
    expect(now(), isEmpty);
    clock.advance(const Duration(hours: 1));
    expect(now(), hasLength(1));
    hidden.hide(notice);
    clock.advance(const Duration(hours: 1));
    expect(now(), isEmpty);
    // Kept on this device, and never synced.
    expect(store.history().length, 1);
    expect(store.deviceValue('notices'), contains('habits'));
    app.dispose();
  });

  testWidgets('each kind can be turned off', (t) async {
    fillStore(store);
    clock.current = DateTime(2026, 12, 26, 21, 30);
    now();
    // The review queue waits for the first frame.
    await t.pump(const Duration(milliseconds: 1));
    expect(
      {for (final n in now()) n.kind},
      {NoticeKind.reviews, NoticeKind.habits},
    );
    final settings = repos.of(RecordTypes.settings);
    settings.save(
      (settings.get(Settings.recordId) ?? const Settings()).copyWith(
        notifyReviews: false,
        notifyHabits: false,
      ),
      message: 's',
    );
    await t.pump();
    expect(now(), isEmpty);
    app.dispose();
  });

  testWidgets('the system gets a week of reminders', (t) async {
    habit();
    event('a', DateTime(2026, 12, 27, 6));
    event('b', DateTime(2026, 12, 27, 6, 30));
    event('c', DateTime(2026, 12, 27, 9));
    expect(await app.read(sendsNoticesProvider.notifier).turn(true), isTrue);
    final sent = system.scheduled;
    expect(sent.where((n) => n.page == 'habits'), hasLength(7));
    expect(sent.map((n) => n.id).toSet(), hasLength(sent.length));
    // One is over when the quiet hours end, and one waits for their end.
    expect(
      [
        for (final n in sent)
          if (n.page == 'calendar') (n.title, n.at),
      ],
      [
        ('Lab b', DateTime(2026, 12, 27, 7)),
        ('Lab c', DateTime(2026, 12, 27, 8, 50)),
      ],
    );
    await app.read(sendsNoticesProvider.notifier).turn(false);
    expect(system.scheduled, isEmpty);
    app.dispose();
  });

  testWidgets('a system that refuses leaves them off', (t) async {
    system.allows = false;
    expect(await app.read(sendsNoticesProvider.notifier).turn(true), isFalse);
    expect(app.read(sendsNoticesProvider), isFalse);
    app.dispose();
  });

  testWidgets('without a schedule each one is shown once', (t) async {
    system.canSchedule = false;
    event('a', DateTime(2026, 12, 26, 10, 12));
    await app.read(sendsNoticesProvider.notifier).turn(true);
    expect(system.shown, isEmpty);
    clock.current = DateTime(2026, 12, 26, 10, 5);
    now();
    await t.pump();
    await app.read(noticeSenderProvider).update();
    expect(system.shown.single.title, 'Lab a');
    app.dispose();
  });

  testWidgets('the list fits and says what to do', (t) async {
    fillStore(store);
    clock.current = DateTime(2026, 12, 26, 21, 30);
    useStore(store, clock: clock);
    await pumpAt(
      t,
      Builder(
        builder: (context) => GestureDetector(
          onTap: () => openNotices(context),
          child: const Text('go'),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('Dismiss'), findsNWidgets(2));
    await t.tap(find.text('Dismiss').first);
    await t.pumpAndSettle();
    expect(find.text('Dismiss'), findsOneWidget);
    await expectNoOverflowEverywhere(
      t,
      (_) => Builder(
        builder: (context) => GestureDetector(
          onTap: () => openNotices(context),
          child: const Text('go'),
        ),
      ),
      after: () async {
        await t.tap(find.text('go'));
        await t.pumpAndSettle();
      },
    );
  });

  testWidgets('private reminders hide with the diary', (t) async {
    repos
        .of(RecordTypes.settings)
        .save(const Settings().copyWith(notifyDiary: true), message: 's');
    clock.current = DateTime(2026, 12, 26, 21, 30);
    expect(now().single.args, Day(2026, 12, 26));
    app.read(privateHiddenProvider.notifier).set(true);
    expect(now(), isEmpty);
    app.dispose();
  });
}
