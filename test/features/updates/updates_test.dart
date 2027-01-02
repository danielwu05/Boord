import 'dart:convert';

import 'package:borrd/core/clock.dart';
import 'package:borrd/core/version.dart';
import 'package:borrd/data/providers.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/updates/update_state.dart';
import 'package:borrd/features/updates/updates_module.dart';
import 'package:borrd/features/updates/updates_section.dart';
import 'package:borrd/platform/system_notices.dart';
import 'package:borrd/platform/updater.dart';
import 'package:borrd/platform/web.dart';
import 'package:borrd/shell/notices.dart';
import 'package:borrd/shell/registry.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';

const _content = 'the new app';

Map<String, Object?> _latest(String version, {String? digest, bool? draft}) => {
  'tag_name': 'v$version',
  'draft': draft ?? false,
  'prerelease': false,
  'body': '## New\n\n- **Bills** that\n  repeat\n',
  'assets': [
    {
      'name': 'borrd-$version.test',
      'size': _content.length,
      'digest': 'sha256:${digest ?? sha256.convert(utf8.encode(_content))}',
      'browser_download_url': '$releasesPage/download/v$version/file',
    },
  ],
};

void main() {
  late FakeClock clock;
  late Store store;
  late FakeWeb web;
  late FakeUpdater updater;
  late Object? latest;

  List<Override> overrides() => [
    storeProvider.overrideWithValue(store),
    clockProvider.overrideWithValue(clock),
    webProvider.overrideWithValue(web),
    updaterProvider.overrideWithValue(updater),
    modulesProvider.overrideWithValue(const [UpdatesModule()]),
  ];

  setUp(() {
    clock = FakeClock(DateTime(2026, 12, 26, 10));
    store = Store.memory(clock: clock);
    addTearDown(store.close);
    latest = _latest('9.1.0');
    updater = FakeUpdater();
    addTearDown(() {
      for (final folder in updater.folders) {
        folder.deleteSync(recursive: true);
      }
    });
    web = FakeWeb(
      (_, url, _, _) => WebAnswer(
        200,
        utf8.encode(
          url.host == 'api.github.com' ? jsonEncode(latest) : _content,
        ),
      ),
    );
  });

  ProviderContainer open([List<Override> more = const []]) {
    final app = ProviderContainer(overrides: [...overrides(), ...more]);
    addTearDown(app.dispose);
    return app;
  }

  test('a newer version is found, told once and remembered', () async {
    final app = open();
    expect(app.read(currentNoticesProvider), isEmpty);
    await app.read(updateProvider.notifier).check();
    final notice = app.read(currentNoticesProvider).single;
    expect(notice.title, 'borrd 9.1.0 is here');
    expect((notice.pageId, notice.args), ('settings', 'updates'));
    app.read(hiddenNoticesProvider.notifier).hide(notice);
    expect(app.read(currentNoticesProvider), isEmpty);

    // Also on another day, after a restart.
    clock.advance(const Duration(days: 30));
    final later = open();
    expect(later.read(updateProvider).release!.version, '9.1.0');
    expect(later.read(currentNoticesProvider), isEmpty);
    latest = _latest('9.2.0');
    await later.read(updateProvider.notifier).check();
    expect(
      later.read(currentNoticesProvider).single.title,
      'borrd 9.2.0 is here',
    );
  });

  test('the system shows it too, where notices are scheduled', () async {
    final system = FakeNotices();
    final app = open([systemNoticesProvider.overrideWithValue(system)]);
    await app.read(sendsNoticesProvider.notifier).turn(true);
    expect(system.shown, isEmpty);
    await app.read(updateProvider.notifier).check();
    await app.read(noticeSenderProvider).update();
    await app.read(noticeSenderProvider).update();
    expect(system.shown.single.page, 'settings#updates');
  });

  test('the same, older and unfinished versions are no update', () async {
    final app = open();
    for (final answer in [
      _latest(appVersion),
      _latest('0.9.0'),
      _latest('9.1.0', draft: true),
      {..._latest('9.1.0'), 'assets': <Object>[]},
    ]) {
      latest = answer;
      await app.read(updateProvider.notifier).check();
      final state = app.read(updateProvider);
      expect((state.release, state.problem), (null, null));
      expect(state.checkedAt, isNotNull);
    }
  });

  test('it looks once a day, and not at all when turned off', () async {
    final app = open();
    final updates = app.read(updateProvider.notifier);
    Future<int> wake() async {
      updates.wake();
      await pumpEventQueue();
      return web.asked.length;
    }

    expect(await wake(), 1);
    clock.advance(const Duration(hours: 23));
    expect(await wake(), 1);
    clock.advance(const Duration(hours: 2));
    expect(await wake(), 2);
    updates.setAuto(false);
    clock.advance(const Duration(days: 9));
    expect(await wake(), 2);
    expect(open().read(updateProvider).auto, isFalse);
  });

  test('offline, it says so only when asked', () async {
    web.onSend = null;
    final app = open();
    final updates = app.read(updateProvider.notifier);
    await updates.check(quiet: true);
    expect(app.read(updateProvider).problem, isNull);
    await updates.check();
    expect(app.read(updateProvider).problem, 'You are offline.');
  });

  test('the update is downloaded once and installed', () async {
    final app = open();
    final updates = app.read(updateProvider.notifier);
    await updates.check();
    updater.problem = 'Allow it first.';
    await updates.install();
    expect(app.read(updateProvider).problem, 'Allow it first.');
    updater.problem = null;
    await updates.install();
    expect(updater.installed, [_content]);
    expect(app.read(updateProvider).problem, isNull);
    expect(web.asked.where((a) => a.contains('/download/')), hasLength(1));
  });

  test('a damaged download is not installed', () async {
    latest = _latest('9.1.0', digest: '0' * 64);
    final app = open();
    await app.read(updateProvider.notifier).check();
    await app.read(updateProvider.notifier).install();
    expect(updater.installed, isEmpty);
    expect(app.read(updateProvider).problem, contains('damaged'));
  });

  test('files from elsewhere are not taken', () {
    final answer = _latest('9.1.0');
    ((answer['assets']! as List).single as Map)['browser_download_url'] =
        'https://example.com/file';
    expect(Release.fromGitHub(answer, updater), isNull);
  });

  testWidgets('the settings show the version and the update', (tester) async {
    await pumpAt(
      tester,
      const UpdatesSection(),
      store: store,
      clock: clock,
      overrides: overrides().skip(2).toList(),
    );
    expect(find.text('This is borrd $appVersion'), findsOneWidget);
    await tester.tap(find.text('Check now'));
    await tester.pumpAndSettle();
    expect(find.text('borrd 9.1.0 is here'), findsOneWidget);
    expect(find.text('Update now'), findsOneWidget);
    await tester.tap(find.text("What's new"));
    await tester.pumpAndSettle();
    expect(find.text('New\n\n• Bills that repeat'), findsOneWidget);
  });

  testWidgets('without a way to update itself, it says where', (tester) async {
    updater.canInstall = false;
    await pumpAt(
      tester,
      const UpdatesSection(),
      store: store,
      clock: clock,
      overrides: overrides().skip(2).toList(),
    );
    await tester.tap(find.text('Check now'));
    await tester.pumpAndSettle();
    expect(find.textContaining(releasesPage), findsOneWidget);
    expect(find.text('Update now'), findsNothing);
    expect(find.text('Copy the link'), findsOneWidget);
  });

  testWidgets('nothing overflows', (tester) async {
    store.setDeviceValue(
      'update',
      jsonEncode({
        'release': Release.fromGitHub(latest, updater)!.toJson(),
        'found': '2026-12-26T08:00:00Z',
      }),
    );
    useStore(store, clock: clock);
    await expectNoOverflowEverywhere(
      tester,
      (_) => const SingleChildScrollView(child: UpdatesSection()),
    );
  });
}
