import 'package:flutter_test/flutter_test.dart';
import 'package:leaf_doctor/core/weather.dart';

/// Open-Meteo's answer shape, values made up: [hours] of (temp, humidity, wind, rain chance,
/// rain mm), hourly from 00:00 on 12 Dec.
Map<String, dynamic> forecastJson({String now = '2026-12-12T09:15', List<List<num>>? hours}) {
  final hs = hours ?? List.generate(48, (_) => [24, 70, 6, 10, 0]);
  String t(int i) => '2026-12-${12 + i ~/ 24}T${(i % 24).toString().padLeft(2, '0')}:00';
  return {
    'current': {'time': now, 'temperature_2m': 24.4, 'relative_humidity_2m': 70, 'weather_code': 1, 'wind_speed_10m': 6.1},
    'hourly': {
      'time': [for (var i = 0; i < hs.length; i++) t(i)],
      'temperature_2m': [for (final h in hs) h[0]],
      'relative_humidity_2m': [for (final h in hs) h[1]],
      'wind_speed_10m': [for (final h in hs) h[2]],
      'precipitation_probability': [for (final h in hs) h[3]],
      'precipitation': [for (final h in hs) h[4]],
      'weather_code': [for (final h in hs) h.length > 5 ? h[5] : 1],
    },
    'daily': {'time': ['2026-12-12', '2026-12-13'], 'temperature_2m_max': [27.0, 26.0], 'temperature_2m_min': [15.0, 14.0]},
  };
}

Hour hr(int hour, {double temp = 24, double humidity = 70, double wind = 6, double chance = 10, double rain = 0, int day = 12}) =>
    Hour(DateTime(2026, 12, day, hour), temp, humidity, wind, chance, rain);

void main() {
  test('the forecast starts at the current hour', () {
    final f = Forecast.parse(forecastJson());
    expect(f.hours.first.time, DateTime(2026, 12, 12, 9));
    expect(f.hours.length, 48 - 9);
    expect((f.temp, f.code, f.hours.first.code), (24.4, 1, 1));
    // each day's highest and lowest, by date: a forecast kept since yesterday has today as its second day
    expect(f.dayOf(DateTime(2026, 12, 12, 9)), (date: DateTime(2026, 12, 12), max: 27.0, min: 15.0));
    expect(f.dayOf(DateTime(2026, 12, 13, 23, 59))?.max, 26.0);
    expect(f.dayOf(DateTime(2026, 12, 14)), isNull);
  });

  test('a forecast kept from before the hourly weather code still reads', () {
    final j = forecastJson();
    (j['hourly'] as Map).remove('weather_code');
    (j['daily'] as Map).remove('time');
    final f = Forecast.parse(j);
    expect((f.hours.first.code, f.days.length, f.temp), (null, 0, 24.4));
  });

  test('"now" is the slot that holds the clock time, not the first hour of a kept forecast', () {
    final hours = [hr(9), hr(10), hr(11)];
    int at(int h, int m) => nowIndex(hours, DateTime(2026, 12, 12, h, m));
    // a phone clock up to 10 min slow at the hour turn still gets the first hour
    expect([at(8, 49), at(8, 50), at(9, 0), at(9, 59), at(10, 0), at(11, 59), at(12, 0)], [-1, 0, 0, 0, 1, 2, -1]);
    expect(nowIndex(hours, DateTime(2026, 12, 13, 10)), -1); // next day, past the forecast: no advice
    expect(nowIndex(const [], DateTime(2026, 12, 12, 9)), -1);
  });

  test('"now" is Bangladesh time whatever zone the phone is set to', () {
    expect(dhakaTime(DateTime.utc(2026, 12, 12, 17, 59)), DateTime(2026, 12, 12, 23, 59));
    expect(dhakaTime(DateTime.utc(2026, 12, 12, 18)), DateTime(2026, 12, 13)); // the day turns at 18:00 UTC
    expect(dhakaTime(DateTime.utc(2026, 12, 12, 3, 30).toLocal()), DateTime(2026, 12, 12, 9, 30)); // phone-local, like now()
  });

  test('spraying: each threshold at its boundary', () {
    Spray at(Hour h) => sprayCheck([h], 0).rating;
    expect(at(hr(9)), Spray.good);
    // daylight is 06:00 to 17:59
    expect([at(hr(5)), at(hr(6)), at(hr(17)), at(hr(18))], [Spray.bad, Spray.good, Spray.good, Spray.bad]);
    // wind near the ground (FAO 2001): under 3 km/h bad, 3-7 good, over 7 fair, over 10 bad. The forecast is
    // at 10 m and x0.748 brings it to 2 m, so the 10 m edges are 4.011, 9.359 and 13.370 (computed in Python)
    expect(<double>[4.0, 4.02, 9.35, 9.37, 13.36, 13.38].map((w) => at(hr(9, wind: w))),
        [Spray.bad, Spray.good, Spray.good, Spray.fair, Spray.fair, Spray.bad]);
    // rain chance (%): under 30 good, 30-49 fair, 50+ bad; 0.2 mm of forecast rain is bad
    expect([29, 30, 49, 50].map((c) => at(hr(9, chance: c.toDouble()))), [Spray.good, Spray.fair, Spray.fair, Spray.bad]);
    expect([at(hr(9, rain: 0.1)), at(hr(9, rain: 0.2))], [Spray.good, Spray.bad]);
    // heat counts only with dry air: 25 degC and humidity under 50%
    expect([at(hr(9, temp: 25, humidity: 49)), at(hr(9, temp: 25, humidity: 50)), at(hr(9, temp: 24.9, humidity: 30)),
        at(hr(9, temp: 40, humidity: 80))], [Spray.fair, Spray.good, Spray.good, Spray.good]);
  });

  test('rain: slots 0-2 (to ~2 h after spraying) say no, slots 3-4 say caution, slot 5 is ignored', () {
    List<Hour> rainAt(int slot) => [for (var i = 0; i < 6; i++) hr(9 + i, chance: i == slot ? 80 : 10)];
    expect([for (var s = 0; s < 6; s++) sprayCheck(rainAt(s), 0).rating],
        [Spray.bad, Spray.bad, Spray.bad, Spray.fair, Spray.fair, Spray.good]);
  });

  test('every reason is named', () {
    expect(sprayCheck([hr(20, chance: 60, wind: 20, temp: 36, humidity: 40)], 0).reasons,
        ['r_night', 'r_rain', 'r_wind', 'r_hot']);
    expect(sprayCheck([hr(9, wind: 1)], 0).reasons, ['r_calm']);
  });

  test('next good hour skips rain and night, into tomorrow', () {
    final hs = [
      for (var i = 0; i < 18; i++)
        hr((16 + i) % 24, day: 12 + (16 + i) ~/ 24, chance: i < 2 ? 90 : 10), // rain at 16:00-17:00
    ];
    expect(nextGoodHour(hs)!.time, DateTime(2026, 12, 13, 6));
    expect(nextGoodHour([hr(19), hr(20)]), isNull);
  });
}
