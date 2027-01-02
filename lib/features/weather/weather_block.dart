import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../platform/web.dart';
import '../../shell/format.dart';
import '../../shell/problem.dart';
import '../../theme/borrd_theme.dart';
import '../../ui/ui.dart';
import 'weather_state.dart';

/// What the codes of the World Meteorological Organization mean.
(String, IconData) weatherKind(int code) => switch (code) {
  0 => ('Clear', Icons.wb_sunny_outlined),
  1 || 2 => ('Partly cloudy', Icons.wb_cloudy_outlined),
  3 => ('Cloudy', Icons.cloud_outlined),
  45 || 48 => ('Fog', Icons.foggy),
  >= 51 && <= 57 => ('Drizzle', Icons.grain_outlined),
  >= 61 && <= 67 => ('Rain', Icons.water_drop_outlined),
  >= 71 && <= 77 || 85 || 86 => ('Snow', Icons.ac_unit_outlined),
  >= 80 && <= 82 => ('Showers', Icons.water_drop_outlined),
  >= 95 => ('Thunderstorm', Icons.thunderstorm_outlined),
  _ => ('Unsettled', Icons.cloud_outlined),
};

/// The weather on Today.
class WeatherBlock extends ConsumerWidget {
  const WeatherBlock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final weather = ref.watch(weatherProvider);
    final place = weather.place;
    if (place == null) {
      return Block(
        title: 'Weather',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            const Empty('No place chosen yet.'),
            Btn(
              'Choose a place',
              small: true,
              onPressed: () => openWeatherPlace(context),
            ),
          ],
        ),
      );
    }
    ref.watch(todayProvider);
    final now = ref.watch(clockProvider).now();
    final time24 = ref.watch(settingsProvider.select((s) => s.time24));
    final forecast = weather.forecast;
    final current = forecast?.hourAt(now);
    final mute = body(context, size: 12.8, color: BorrdTheme.of(context).mute);
    String degrees(double value) =>
        '${(weather.fahrenheit ? value * 9 / 5 + 32 : value).round()}°'
            .replaceFirst(RegExp(r'^-0°$'), '0°');
    final List<Widget> parts;
    if (forecast == null || current == null) {
      parts = [
        Text(weather.problem ?? 'Getting the weather…', style: body(context)),
        if (weather.problem != null)
          Align(
            alignment: Alignment.centerLeft,
            child: Btn(
              'Try again',
              small: true,
              onPressed: () =>
                  unawaited(ref.read(weatherProvider.notifier).refresh()),
            ),
          ),
      ];
    } else {
      final (name, icon) = weatherKind(current.code);
      parts = [
        Row(
          spacing: 12,
          children: [
            Icon(icon, size: 34, color: BorrdTheme.of(context).accent),
            Text(degrees(current.degrees), style: display(context, size: 30)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name),
                  if (forecast.today(now) case (final low, final high))
                    Text('${degrees(low)} to ${degrees(high)}', style: mute),
                ],
              ),
            ),
          ],
        ),
        Row(
          children: [
            for (final hour in forecast.next(now))
              Expanded(
                child: Semantics(
                  label: weatherKind(hour.code).$1,
                  child: Column(
                    spacing: 3,
                    children: [
                      FittedBox(
                        child: Text(
                          // Already the local time of the place.
                          formatTime(
                            DateTime(2000, 1, 1, hour.at.hour),
                            time24: time24,
                          ),
                          style: mute,
                        ),
                      ),
                      Icon(weatherKind(hour.code).$2, size: 20),
                      Text(degrees(hour.degrees)),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ];
    }
    return Block(
      title: 'Weather',
      trailing: Btn(
        place.name,
        small: true,
        onPressed: () => openWeatherPlace(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          ...parts,
          Text('Weather data by Open-Meteo.com', style: mute),
        ],
      ),
    );
  }
}

Future<void> openWeatherPlace(BuildContext context) => showBorrdDialog<void>(
  context,
  title: 'Weather',
  builder: (_) => const _PlaceDialog(),
);

class _PlaceDialog extends ConsumerStatefulWidget {
  const _PlaceDialog();

  @override
  ConsumerState<_PlaceDialog> createState() => _PlaceDialogState();
}

class _PlaceDialogState extends ConsumerState<_PlaceDialog> {
  String _name = '';
  List<Place>? _found;
  String? _problem;
  bool _isBusy = false;

  Future<void> _find() async {
    if (_name.trim().length < 2 || _isBusy) return;
    setState(() {
      _isBusy = true;
      _problem = null;
    });
    List<Place>? found;
    String? problem;
    try {
      found = await ref.read(weatherProvider.notifier).find(_name);
    } on WebException catch (error) {
      problem = error.message;
    }
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      _found = found;
      _problem = problem;
    });
  }

  void _choose(Place? place) {
    ref.read(weatherProvider.notifier).choose(place);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final weather = ref.watch(weatherProvider);
    final found = _found;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Field(
          label: 'Town or city',
          child: TextInput(
            autofocus: true,
            hint: weather.place?.name,
            onChanged: (text) => _name = text,
            onSubmitted: (_) => _find(),
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn(
            _isBusy ? 'Searching…' : 'Search',
            primary: true,
            onPressed: _isBusy ? null : _find,
          ),
        ),
        if (_problem case final problem?) Problem(problem),
        if (found != null)
          if (found.isEmpty)
            const Empty('No place with this name.')
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final place in found)
                  ListRow(
                    text: place.name,
                    sub: place.region.isEmpty ? null : place.region,
                    onTap: () => _choose(place),
                  ),
              ],
            ),
        Seg(
          options: const [(false, 'Celsius'), (true, 'Fahrenheit')],
          value: weather.fahrenheit,
          onChanged: ref.read(weatherProvider.notifier).setFahrenheit,
        ),
        Text(
          'The forecast comes from Open-Meteo, a free service. It gets what '
          'you search for and where the place is, and nothing else. Both stay '
          'on this device and do not sync.',
          style: body(context, size: 13.6, color: BorrdTheme.of(context).mute),
        ),
        if (weather.place != null)
          Align(
            alignment: Alignment.centerLeft,
            child: Btn(
              'Forget ${weather.place!.name}',
              small: true,
              onPressed: () => _choose(null),
            ),
          ),
      ],
    );
  }
}
