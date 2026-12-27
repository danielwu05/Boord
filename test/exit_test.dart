import 'dart:io';
import 'dart:ui' show AppExitResponse;

import 'package:borrd/app.dart';
import 'package:borrd/core/clock.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/exit_binding.dart';
import 'package:borrd/features/diary/diary_drafts.dart';
import 'package:borrd/main.dart';
import 'package:borrd/shell/nav.dart';
import 'package:borrd/shell/shell.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/lock.dart';

/// The binding of the tests with what the app adds to its own.
class _Binding extends AutomatedTestWidgetsFlutterBinding with ExitBinding {}

void main() {
  final binding = _Binding();
  final clock = FakeClock(DateTime(2026, 12, 26, 10));
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('borrd_exit');
    addTearDown(() => dir.deleteSync(recursive: true));
  });

  Future<ProviderContainer> start(WidgetTester tester) async {
    final app = await tester.runAsync(
      () => openApp(
        support: () async => dir,
        clock: clock,
        overrides: FakeSystem(clock).overrides(),
      ),
    );
    await tester.pumpWidget(app!);
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(BorrdApp)));
  }

  /// What the next start would read.
  T stored<T>(T Function(ProviderContainer) read) {
    final store = Store.open('${dir.path}/borrd.db', clock: clock);
    final container = ProviderContainer(
      overrides: [
        storeProvider.overrideWithValue(store),
        clockProvider.overrideWithValue(clock),
      ],
    );
    try {
      return read(container);
    } finally {
      container.dispose();
      store.close();
    }
  }

  Matcher isClosed() => throwsA(anything);

  Future<AppExitResponse> exit(WidgetTester tester) async {
    AppExitResponse? response;
    binding.handleRequestAppExit().then((given) => response = given);
    for (var i = 0; i < 10 && response == null; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    return response!;
  }

  /// Takes the app away, which draws nothing any more.
  Future<void> leave(WidgetTester tester) {
    expect(tester.takeException(), isNull);
    binding.onExit = null;
    return tester.pumpWidget(const SizedBox());
  }

  Task task(String title) => Task(id: '', title: title);

  testWidgets('closes the store after an open editor has saved its text', (
    tester,
  ) async {
    final container = await start(tester);
    goTo(tester.element(find.byType(Shell)), 'diary');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, 'Typed just now');
    // No pause, so nothing was stored yet.
    expect(await exit(tester), AppExitResponse.exit);
    expect(() => container.read(storeProvider).conflicts(), isClosed());
    expect(
      stored(
        (c) =>
            c.read(diaryDraftsProvider.notifier).textOf(c.read(todayProvider)),
      ),
      'Typed just now',
    );
    await leave(tester);
  });

  testWidgets('waits for what saves last, also a moment later', (tester) async {
    final container = await start(tester);
    final last = AppLifecycleListener(
      onExitRequested: () async {
        await Future<void>.value();
        container.read(taskRepoProvider).save(task('One'), message: 'Test');
        Future.microtask(
          () =>
              container.read(taskRepoProvider).save(task('Two'), message: 'T'),
        );
        return AppExitResponse.exit;
      },
    );
    addTearDown(last.dispose);
    await exit(tester);
    expect(() => container.read(storeProvider).conflicts(), isClosed());
    expect(stored((c) => c.read(tasksProvider).length), 2);
    await leave(tester);
  });

  testWidgets('leaves the store open when something refuses to exit', (
    tester,
  ) async {
    final container = await start(tester);
    var refuses = true;
    final last = AppLifecycleListener(
      onExitRequested: () async =>
          refuses ? AppExitResponse.cancel : AppExitResponse.exit,
    );
    addTearDown(last.dispose);
    expect(await exit(tester), AppExitResponse.cancel);
    container.read(taskRepoProvider).save(task('Later'), message: 'Test');
    refuses = false;
    expect(await exit(tester), AppExitResponse.exit);
    expect(stored((c) => c.read(tasksProvider).single.title), 'Later');
    await leave(tester);
  });

  testWidgets('closes it when the app is detached, after the last save', (
    tester,
  ) async {
    final container = await start(tester);
    final last = AppLifecycleListener(
      onDetach: () =>
          container.read(taskRepoProvider).save(task('Last'), message: 'Test'),
    );
    addTearDown(last.dispose);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    container.read(taskRepoProvider).save(task('Paused'), message: 'Test');
    binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);
    await tester.pump(const Duration(milliseconds: 100));
    expect(() => container.read(storeProvider).conflicts(), isClosed());
    expect(stored((c) => c.read(tasksProvider).length), 2);
    await leave(tester);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
}
