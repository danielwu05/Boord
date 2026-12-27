import 'package:borrd/core/clock.dart';
import 'package:borrd/data/repo.dart';
import 'package:borrd/data/settings.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/settings/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';
import 'shots.dart';

void main() {
  for (final brightness in Brightness.values) {
    for (final (name, size) in const [
      ('390', Size(390, 2800)),
      ('820', Size(820, 1800)),
      ('1366', Size(1366, 1550)),
    ]) {
      testWidgets('settings $name ${brightness.name}', skip: !drawShots, (
        tester,
      ) async {
        final clock = FakeClock(testTime);
        final store = Store.memory(clock: clock);
        addTearDown(store.close);
        final light = brightness == Brightness.light;
        Repos(store, clock: clock)
            .of(RecordTypes.settings)
            .save(
              const Settings().copyWith(
                theme: light ? ThemeMode.light : ThemeMode.dark,
                userName: 'Marina',
                accent: light && name == '390' ? const Color(0xffffd54a) : null,
              ),
              message: 'Set up',
            );
        // The page has less than the window: the sidebar takes 240.
        await pumpAt(
          tester,
          SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              size.width > 1000 ? 250 : 14,
              14,
              14,
              0,
            ),
            child: const SettingsPage(),
          ),
          size: size,
          store: store,
          clock: clock,
          brightness: brightness,
        );
        await saveShot(tester, 'settings-$name-${brightness.name}');
        if (name == '820') return;
        await tester.tap(find.textContaining(RegExp('Choose a colour|^#')));
        await tester.pumpAndSettle();
        await saveShot(tester, 'accent-$name-${brightness.name}');
      });
    }
  }
}
