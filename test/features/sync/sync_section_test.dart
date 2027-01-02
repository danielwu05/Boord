import 'dart:convert';

import 'package:borrd/core/clock.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/data/sync/cloud.dart';
import 'package:borrd/features/sync/sync_dialogs.dart';
import 'package:borrd/features/sync/sync_module.dart';
import 'package:borrd/features/sync/sync_section.dart';
import 'package:borrd/features/sync/sync_state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';

void main() {
  late Store store;

  setUp(() {
    store = Store.memory(clock: FakeClock(testTime));
    addTearDown(store.close);
    useStore(store);
  });

  void turnOn() => store.setDeviceValue(
    'sync',
    jsonEncode(
      SyncState(
        isOn: true,
        serverAddress: 'https://cloud.example.com/remote.php/dav/files/me',
        name: 'Laptop',
        lastAt: testTime.subtract(const Duration(hours: 1)),
        devices: [
          for (final name in ['Phone', 'A tablet with a rather long name'])
            OtherDevice(
              info: DeviceInfo(id: name, name: name, at: testTime),
              byServer: true,
              byLan: true,
            ),
        ],
      ).toJson(),
    ),
  );

  Widget page() => const SingleChildScrollView(
    child: Column(children: [SyncSection(), SyncBlock()]),
  );

  testWidgets('fits before and after it is set up', (tester) async {
    await expectNoOverflowEverywhere(tester, (_) => page());
    expect(find.text('Join with a code'), findsOneWidget);
    turnOn();
    await expectNoOverflowEverywhere(tester, (_) => page());
    expect(find.text('Synced at 09:00'), findsWidgets);
    expect(find.text('Phone'), findsWidgets);
  });

  for (final (name, open) in [
    ('set up', openSetUpSync),
    ('server', openSyncServer),
    ('join', openJoinSync),
  ]) {
    testWidgets('the window "$name" fits', (tester) async {
      await expectNoOverflowEverywhere(
        tester,
        (_) => Builder(
          builder: (context) => GestureDetector(
            onTap: () => open(context),
            child: const Text('go'),
          ),
        ),
        after: () async {
          await tester.tap(find.text('go'));
          await tester.pumpAndSettle();
        },
      );
    });
  }

  testWidgets('a short or mistyped passphrase is refused', (tester) async {
    await pumpAt(tester, page(), size: desktop);
    await tester.tap(find.text('Set up sync').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Local network only'));
    await tester.pump();
    final fields = find.byType(EditableText);
    Future<void> enter(String one, String two) async {
      await tester.enterText(fields.at(0), one);
      await tester.enterText(fields.at(1), two);
      await tester.tap(find.text('Start syncing'));
      await tester.pump();
    }

    await enter('short', 'short');
    expect(find.textContaining('at least 10'), findsOneWidget);
    await enter('long enough now', 'long enough not');
    expect(find.textContaining('not the same'), findsOneWidget);
  });
}
