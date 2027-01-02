import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../platform/web.dart';

/// A place that the user picked.
@immutable
class Place {
  const Place({
    required this.name,
    required this.region,
    required this.latitude,
    required this.longitude,
  });

  final String name;

  /// What tells it from others of that name, such as `Bavaria, Germany`.
  final String region;
  final double latitude, longitude;

  Map<String, Object?> toJson() => {
    'name': name,
    'region': region,
    'latitude': latitude,
    'longitude': longitude,
  };

  /// Throws when [json] is damaged.
  factory Place.fromJson(Map<Object?, Object?> json) => Place(
    name: json['name']! as String,
    region: json['region']! as String,
    latitude: (json['latitude']! as num).toDouble(),
    longitude: (json['longitude']! as num).toDouble(),
  );
}

/// The weather at one time, which is the local one of the place.
typedef WeatherHour = ({DateTime at, double degrees, int code});

/// A forecast as Open-Meteo sends it, in degrees Celsius.
@immutable
class Forecast {
  const Forecast({
    required this.hours,
    required this.highs,
    required this.offset,
  });

  final List<WeatherHour> hours;

  /// The lowest and highest temperature, by day as in `2027-01-02`.
  final Map<String, (double low, double high)> highs;

  /// Of the place, from UTC.
  final Duration offset;

  /// Throws when [json] is damaged.
  factory Forecast.fromJson(Map<Object?, Object?> json) {
    final hourly = json['hourly']! as Map, daily = json['daily']! as Map;
    final times = hourly['time'] as List, days = daily['time'] as List;
    double? number(Map values, String name, int i) =>
        ((values[name] as List)[i] as num?)?.toDouble();
    return Forecast(
      offset: Duration(seconds: json['utc_offset_seconds']! as int),
      hours: [
        for (var i = 0; i < times.length; i++)
          if ((
                number(hourly, 'temperature_2m', i),
                number(hourly, 'weather_code', i),
              )
              case (final degrees?, final code?))
            (
              at: DateTime.parse('${times[i]}Z'),
              degrees: degrees,
              code: code.toInt(),
            ),
      ],
      highs: {
        for (var i = 0; i < days.length; i++)
          if ((
                number(daily, 'temperature_2m_min', i),
                number(daily, 'temperature_2m_max', i),
              )
              case (final low?, final high?))
            days[i] as String: (low, high),
      },
    );
  }

  /// The time at the place, as in [hours].
  DateTime localTime(DateTime now) => now.toUtc().add(offset);

  /// The hour that [now] is in, or null when the forecast is too old.
  WeatherHour? hourAt(DateTime now) {
    final local = localTime(now);
    for (final hour in hours) {
      final since = local.difference(hour.at);
      if (!since.isNegative && since < const Duration(hours: 1)) return hour;
    }
    return null;
  }

  /// Four times after [now], three hours apart.
  List<WeatherHour> next(DateTime now) {
    final local = localTime(now);
    return [
      for (final hour in hours)
        if (hour.at.isAfter(local) && hour.at.hour % 3 == 0) hour,
    ].take(4).toList();
  }

  (double low, double high)? today(DateTime now) =>
      highs[localTime(now).toIso8601String().substring(0, 10)];
}

@immutable
class WeatherState {
  const WeatherState({
    this.place,
    this.fahrenheit = false,
    this.forecast,
    this.at,
    this.problem,
  });

  final Place? place;
  final bool fahrenheit;
  final Forecast? forecast;

  /// When [forecast] was downloaded.
  final DateTime? at;

  /// Why the last try failed.
  final String? problem;
}

/// The weather at a place. Both stay on this device and are never synced.
final weatherProvider = NotifierProvider<Weather, WeatherState>(Weather.new);

class Weather extends Notifier<WeatherState> {
  static const _key = 'weather';
  static const _every = Duration(hours: 1);

  Map<String, Object?>? _answer;
  bool _isLoading = false;

  @override
  WeatherState build() {
    _answer = null;
    try {
      final text = ref.watch(storeProvider).deviceValue(_key);
      if (text == null) return const WeatherState();
      final json = jsonDecode(text) as Map;
      final answer = json['answer'] as Map<String, Object?>?;
      _answer = answer;
      return WeatherState(
        place: Place.fromJson(json['place'] as Map),
        fahrenheit: json['fahrenheit'] == true,
        forecast: answer == null ? null : Forecast.fromJson(answer),
        at: DateTime.tryParse(json['at'] as String? ?? ''),
      );
    } catch (_) {
      return const WeatherState();
    }
  }

  void _set(WeatherState next) {
    state = next;
    try {
      ref
          .read(storeProvider)
          .setDeviceValue(
            _key,
            next.place == null
                ? null
                : jsonEncode({
                    'place': next.place!.toJson(),
                    'fahrenheit': next.fahrenheit,
                    'answer': _answer,
                    'at': next.at?.toUtc().toIso8601String(),
                  }),
          );
    } catch (_) {
      // It is downloaded again the next time.
    }
  }

  /// Null forgets the place.
  void choose(Place? place) {
    _answer = null;
    _set(WeatherState(place: place, fahrenheit: state.fahrenheit));
    unawaited(refresh());
  }

  void setFahrenheit(bool on) => _set(
    WeatherState(
      place: state.place,
      fahrenheit: on,
      forecast: state.forecast,
      at: state.at,
      problem: state.problem,
    ),
  );

  /// For `FeatureModule.wake`.
  void wake() {
    final at = state.at;
    final now = ref.read(clockProvider).now();
    if (state.place == null ||
        at != null && now.difference(at).abs() < _every) {
      return;
    }
    unawaited(refresh());
  }

  /// Downloads the forecast. Never throws.
  Future<void> refresh() async {
    final place = state.place;
    if (place == null || _isLoading) return;
    _isLoading = true;
    String? problem;
    Map<String, Object?>? answer;
    Forecast? forecast;
    try {
      answer = await _ask('api.open-meteo.com', '/v1/forecast', {
        // About a kilometre: enough for the weather.
        'latitude': place.latitude.toStringAsFixed(2),
        'longitude': place.longitude.toStringAsFixed(2),
        'hourly': 'temperature_2m,weather_code',
        'daily': 'temperature_2m_max,temperature_2m_min',
        'timezone': 'auto',
        'forecast_days': '3',
      });
      forecast = Forecast.fromJson(answer);
    } on WebException catch (error) {
      problem = error.message;
    } catch (_) {
      problem = 'The weather service sent something borrd cannot read.';
    }
    _isLoading = false;
    if (!ref.mounted) return;
    // Another place was picked meanwhile.
    if (!identical(state.place, place)) return refresh();
    if (forecast != null) _answer = answer;
    _set(
      WeatherState(
        place: place,
        fahrenheit: state.fahrenheit,
        forecast: forecast ?? state.forecast,
        at: forecast == null ? state.at : ref.read(clockProvider).now(),
        problem: problem,
      ),
    );
  }

  /// Places called [name]. Throws a [WebException].
  Future<List<Place>> find(String name) async {
    try {
      final answer = await _ask('geocoding-api.open-meteo.com', '/v1/search', {
        'name': name.trim(),
        'count': '8',
        'language': 'en',
      });
      return [
        for (final place in answer['results'] as List? ?? const [])
          Place(
            name: (place as Map)['name'] as String,
            region: {?place['admin1'], ?place['country']}.join(', '),
            latitude: (place['latitude'] as num).toDouble(),
            longitude: (place['longitude'] as num).toDouble(),
          ),
      ];
    } on WebException {
      rethrow;
    } catch (_) {
      throw const WebException(
        'The weather service sent something borrd cannot read.',
      );
    }
  }

  Future<Map<String, Object?>> _ask(
    String host,
    String path,
    Map<String, String> query,
  ) async {
    final answer = await ref
        .read(webProvider)
        .send('GET', Uri.https(host, path, query), most: 1 << 20);
    if (!answer.isOk) {
      throw const WebException(
        'The weather service does not answer now. Try again later.',
      );
    }
    return jsonDecode(utf8.decode(answer.bytes)) as Map<String, Object?>;
  }
}
