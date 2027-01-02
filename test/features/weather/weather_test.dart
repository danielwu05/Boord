import 'dart:convert';

import 'package:borrd/core/clock.dart';
import 'package:borrd/data/store.dart';
import 'package:borrd/features/weather/weather_block.dart';
import 'package:borrd/features/weather/weather_state.dart';
import 'package:borrd/platform/web.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump.dart';

/// As the service answers, for a place two hours ahead of UTC.
Map<String, Object?> _forecast() => {
  'utc_offset_seconds': 7200,
  'hourly': {
    'time': [
      for (var h = 0; h < 48; h++)
        '2026-12-${26 + h ~/ 24}T${'${h % 24}'.padLeft(2, '0')}:00',
    ],
    'temperature_2m': [for (var h = 0; h < 48; h++) h == 40 ? null : h - 12.4],
    'weather_code': [for (var h = 0; h < 48; h++) h % 2 == 0 ? 61 : 0],
  },
  'daily': {
    'time': ['2026-12-26', '2026-12-27'],
    'temperature_2m_max': [11.4, 20],
    'temperature_2m_min': [-12.4, 12],
  },
};

WebAnswer _json(Object? value) =>
    WebAnswer(200, utf8.encode(jsonEncode(value)));

void main() {
  final now = DateTime.utc(2026, 12, 26, 10, 30);
  late FakeWeb web;
  late Store store;

  setUp(() {
    web = FakeWeb(
      (method, url, _, _) => _json(
        url.host.startsWith('geo')
            ? {
                'results': [
                  {
                    'name': 'Riga',
                    'country': 'Latvia',
                    'latitude': 56.94989,
                    'longitude': 24.10567,
                  },
                ],
              }
            : _forecast(),
      ),
    );
    store = Store.memory(clock: FakeClock(now));
    addTearDown(store.close);
    useStore(store, clock: FakeClock(now));
  });

  test('a forecast is read in the time of the place', () {
    final forecast = Forecast.fromJson(_forecast());
    expect(forecast.hourAt(now)!.at.hour, 12);
    expect([for (final h in forecast.next(now)) h.at.hour], [15, 18, 21, 0]);
    expect(forecast.today(now), (-12.4, 11.4));
    expect(forecast.hourAt(now.add(const Duration(days: 9))), isNull);
  });

  testWidgets('a place is found, chosen and remembered', (tester) async {
    Future<void> show() => pumpAt(
      tester,
      const WeatherBlock(),
      overrides: [webProvider.overrideWithValue(web)],
    );
    await show();
    expect(web.asked, isEmpty);
    await tester.tap(find.text('Choose a place'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'riga');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Latvia'));
    await tester.pumpAndSettle();
    expect(find.text('Riga'), findsOneWidget);
    expect(find.text('Rain'), findsOneWidget);
    expect(find.text('-12° to 11°'), findsOneWidget);
    expect(web.asked.last, contains('latitude=56.95&longitude=24.11'));
    expect(store.history(), isEmpty);

    // Offline after a restart, the last forecast still shows.
    web.onSend = null;
    await show();
    expect(find.text('Rain'), findsOneWidget);
    expect(find.text('0°'), findsOneWidget);
  });

  testWidgets('fits', (tester) async {
    store.setDeviceValue(
      'weather',
      jsonEncode({
        'place': const Place(
          name: 'Llanfairpwllgwyngyllgogerychwyrndrobwll',
          region: 'Wales',
          latitude: 1,
          longitude: 2,
        ).toJson(),
        'answer': _forecast(),
        'at': now.toIso8601String(),
      }),
    );
    await expectNoOverflowEverywhere(
      tester,
      (_) => const SingleChildScrollView(child: WeatherBlock()),
    );
    await expectNoOverflowEverywhere(
      tester,
      (_) => const SingleChildScrollView(child: WeatherBlock()),
      after: () async {
        await tester.tap(find.textContaining('Llanfair').first);
        await tester.pumpAndSettle();
      },
    );
  });
}
