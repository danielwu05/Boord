import 'dart:io';

import 'package:borrd/app.dart';
import 'package:borrd/core/clock.dart';
import 'package:borrd/data/models.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/main.dart';
import 'package:borrd/shell/shell.dart';
import 'package:borrd/theme/borrd_theme.dart';
import 'package:borrd/theme/styles.dart';
import 'package:borrd/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/lock.dart';

void main() {
  final clock = FakeClock(DateTime(2026, 12, 26, 10));

  group('the app', () {
    late Store store;

    setUp(() {
      store = Store.memory(clock: clock);
      addTearDown(store.close);
    });

    Future<ProviderContainer> show(WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            storeProvider.overrideWithValue(store),
            clockProvider.overrideWithValue(clock),
            ...FakeSystem(clock).overrides(),
          ],
          child: const BorrdApp(),
        ),
      );
      await tester.pump();
      return ProviderScope.containerOf(tester.element(find.byType(BorrdApp)));
    }

    testWidgets('follows the system theme until one is chosen', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final container = await show(tester);
      BuildContext shell() => tester.element(find.byType(Shell));
      expect(
        BorrdTheme.of(shell()),
        resolveStyle(id: StyleId.classic, brightness: Brightness.dark),
      );
      container
          .read(settingsRepoProvider)
          .save(
            container
                .read(settingsProvider)
                .copyWith(
                  theme: ThemeMode.light,
                  style: StyleId.ios,
                  accent: const Color(0xff123456),
                  font: 'Inter',
                  corners: 2.0,
                ),
            message: 'Test',
          );
      await tester.pumpAndSettle();
      expect(
        BorrdTheme.of(shell()),
        resolveStyle(
          id: StyleId.ios,
          brightness: Brightness.light,
          accent: const Color(0xff123456),
          font: 'Inter',
          corners: 2,
        ),
      );
    });

    testWidgets('its text size multiplies that of the system', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final container = await show(tester);
      container
          .read(settingsRepoProvider)
          .save(
            container.read(settingsProvider).copyWith(textSize: 120),
            message: 'Test',
          );
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(Shell));
      expect(MediaQuery.textScalerOf(context).scale(10), closeTo(18, 0.001));
    });

    testWidgets('checks the day again when it resumes', (tester) async {
      final container = await show(tester);
      final before = container.read(todayProvider);
      final paused = [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ];
      paused.forEach(tester.binding.handleAppLifecycleStateChanged);
      clock.advance(const Duration(days: 1));
      paused.reversed
          .skip(1)
          .forEach(tester.binding.handleAppLifecycleStateChanged);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(container.read(todayProvider), before.addDays(1));
      clock.advance(const Duration(days: -1));
    });
  });

  group('opening the data', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('borrd_main');
      addTearDown(() => dir.deleteSync(recursive: true));
    });

    Future<Widget> open(WidgetTester tester) async => (await tester.runAsync(
      () => openApp(
        support: () async => dir,
        clock: clock,
        overrides: FakeSystem(clock).overrides(),
      ),
    ))!;

    testWidgets('makes a new database, and finds it again', (tester) async {
      dir = Directory('${dir.path}/new')..createSync();
      final app = await open(tester);
      await tester.pumpWidget(app);
      await tester.pump();
      expect(find.byType(Shell), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(BorrdApp)),
      );
      container
          .read(taskRepoProvider)
          .save(
            const Task(id: '', title: 'Kept'),
            message: 'Test',
          );
      container.read(storeProvider).close();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(await open(tester));
      await tester.pump();
      final again = ProviderScope.containerOf(
        tester.element(find.byType(BorrdApp)),
      );
      expect(again.read(tasksProvider).single.title, 'Kept');
      again.read(storeProvider).close();
    });

    testWidgets('a damaged file is shown as an error and left alone', (
      tester,
    ) async {
      final bytes = List.filled(5000, 7);
      final file = File('${dir.path}${Platform.pathSeparator}borrd.db')
        ..writeAsBytesSync(bytes);
      await tester.pumpWidget(await open(tester));
      await tester.pump();
      expect(find.text('Your data could not be opened'), findsOneWidget);
      expect(find.textContaining(file.path), findsOneWidget);
      expect(find.widgetWithText(Btn, 'Try again'), findsOneWidget);
      expect(file.readAsBytesSync(), bytes);
      expect(tester.takeException(), isNull);
    });

    // Closing the app during its very first start can leave one.
    testWidgets('an empty file becomes a new database', (tester) async {
      File('${dir.path}/borrd.db').createSync();
      await tester.pumpWidget(await open(tester));
      await tester.pump();
      expect(find.byType(Shell), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(BorrdApp)),
      );
      expect(container.read(tasksProvider), isEmpty);
      container.read(storeProvider).close();
    });

    testWidgets('a missing folder is an error too', (tester) async {
      final app = await tester.runAsync(
        () => openApp(support: () => throw 'No folder', clock: clock),
      );
      await tester.pumpWidget(app!);
      await tester.pump();
      expect(find.text('Reason: No folder'), findsOneWidget);
    });
  });
}
