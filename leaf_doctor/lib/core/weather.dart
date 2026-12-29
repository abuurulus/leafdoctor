/// Weather and spraying conditions for the farmer's area, from Open-Meteo (free, no key,
/// CC BY 4.0 - the card names it). Only the chosen area's centre leaves the phone, never GPS.
library;

import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

class Place {
  final String name;
  final double lat, lon;
  const Place(this.name, this.lat, this.lon);
  Map<String, dynamic> toJson() => {'name': name, 'lat': lat, 'lon': lon};
  factory Place.fromJson(Map<String, dynamic> j) =>
      Place(j['name'] as String, (j['lat'] as num).toDouble(), (j['lon'] as num).toDouble());
}

class Hour {
  final DateTime time; // Bangladesh clock time, as Open-Meteo sends it for Asia/Dhaka
  final double temp, humidity, wind, rainChance, rain; // degC, %, km/h, %, mm
  final int? code; // WMO weather code; null in a forecast kept from before it was asked for
  const Hour(this.time, this.temp, this.humidity, this.wind, this.rainChance, this.rain, [this.code]);
}

class Forecast {
  final DateTime at;
  final double temp, humidity, wind;
  final int code; // WMO weather code
  final List<({DateTime date, double max, double min})> days;
  final List<Hour> hours; // from the current hour on
  const Forecast(this.at, this.temp, this.humidity, this.wind, this.code, this.days, this.hours);

  /// The highest and lowest of [t]'s day: a forecast kept since yesterday has today as its second day.
  ({DateTime date, double max, double min})? dayOf(DateTime t) =>
      days.where((d) => d.date.year == t.year && d.date.month == t.month && d.date.day == t.day).firstOrNull;

  factory Forecast.parse(Map<String, dynamic> j) {
    final c = j['current'] as Map<String, dynamic>;
    final h = j['hourly'] as Map<String, dynamic>;
    final d = j['daily'] as Map<String, dynamic>?;
    final times = (h['time'] as List).cast<String>();
    final now = c['time'] as String;
    final start = max(0, times.indexOf('${now.substring(0, 13)}:00'));
    double v(Map m, String k, int i) => ((m[k] as List)[i] as num?)?.toDouble() ?? 0;
    final dates = (d?['time'] as List?)?.cast<String>() ?? const [];
    final codes = h['weather_code'] as List?;
    return Forecast(
      DateTime.parse(now),
      (c['temperature_2m'] as num).toDouble(),
      (c['relative_humidity_2m'] as num).toDouble(),
      (c['wind_speed_10m'] as num).toDouble(),
      (c['weather_code'] as num).toInt(),
      [
        for (var k = 0; k < dates.length; k++)
          (date: DateTime.parse(dates[k]), max: v(d!, 'temperature_2m_max', k), min: v(d, 'temperature_2m_min', k)),
      ],
      [
        for (var i = start; i < times.length; i++)
          Hour(DateTime.parse(times[i]), v(h, 'temperature_2m', i), v(h, 'relative_humidity_2m', i),
              v(h, 'wind_speed_10m', i), v(h, 'precipitation_probability', i), v(h, 'precipitation', i),
              (codes?[i] as num?)?.toInt()),
      ],
    );
  }
}

enum Spray { good, fair, bad }

class SprayCheck {
  final Spray rating;
  final List<String> reasons; // l10n keys
  const SprayCheck(this.rating, this.reasons);
}

/// Is hour [i] a good time to spray? The numbers come from extension guidance:
/// - wind, FAO 2001 (Guidelines on good practice for ground application of pesticides, Table 1):
///   3-7 km/h ideal, 7-10 caution; under 3 (calm air: drops hang and drift) or over 10: do not spray.
///   Those are near-ground speeds; Open-Meteo's wind is at 10 m, where it blows harder, so it is
///   first brought down to 2 m with FAO-56 (Allen et al. 1998) eq. 47: u2 = u10 * 4.87 / ln(67.8*10 - 5.42).
/// - rain, FAO 2001: rain 2 h after spraying needs no re-spray for most products; Univ. of Minnesota
///   Extension (2025) aims for 4-6 dry hours. So rain likely within ~2 h = no, within ~4 h = caution.
///   Open-Meteo's hourly rain values cover the hour BEFORE their time stamp, hence 3 and 5 slots.
/// - heat, Rice-Wheat Consortium (Miller & Bellinder 2001): avoid 25 degC and above with low humidity
///   ("low" is not given a number there; under 50% is our reading)
/// Night is never suggested: farmers spray in daylight (RWC: early morning and late afternoon).
// ponytail: one rule for every product; the label of the product in hand always wins.
SprayCheck sprayCheck(List<Hour> hours, int i) {
  final h = hours[i];
  Iterable<Hour> next(int slots) => hours.skip(i).take(slots);
  bool wet(Hour w) => w.rainChance >= 50 || w.rain >= 0.2;
  final reasons = <String>[];
  var bad = false;
  if (h.time.hour < 6 || h.time.hour >= 18) {
    reasons.add('r_night');
    bad = true;
  }
  if (next(3).any(wet)) {
    reasons.add('r_rain');
    bad = true;
  } else if (next(5).any((w) => wet(w) || w.rainChance >= 30)) {
    reasons.add('r_rain');
  }
  // ponytail: 2 m stands in for nozzle height; knapsack nozzles sit lower, so this errs towards "too windy"
  final wind = h.wind * 4.87 / log(67.8 * 10 - 5.42); // = 0.748 * u10
  if (wind < 3) {
    reasons.add('r_calm');
    bad = true;
  } else if (wind > 10) {
    reasons.add('r_wind');
    bad = true;
  } else if (wind > 7) {
    reasons.add('r_wind');
  }
  if (h.temp >= 25 && h.humidity < 50) reasons.add('r_hot');
  return SprayCheck(bad ? Spray.bad : reasons.isEmpty ? Spray.good : Spray.fair, reasons);
}

/// The next hour (from [from] on) that is good to spray, or null within the forecast.
Hour? nextGoodHour(List<Hour> hours, {int from = 0}) {
  for (var i = from; i < hours.length; i++) {
    if (sprayCheck(hours, i).rating == Spray.good) return hours[i];
  }
  return null;
}

/// Bangladesh clock time at moment [t] (UTC+6, no daylight saving): the forecast is asked for in Asia/Dhaka time,
/// so a phone or browser set to another zone must still compare in Dhaka time to find the current hour.
DateTime dhakaTime(DateTime t) {
  final d = t.toUtc().add(const Duration(hours: 6));
  return DateTime(d.year, d.month, d.day, d.hour, d.minute, d.second);
}

/// The hour slot that holds [now], or -1 when the forecast does not cover it. A forecast is kept for offline use,
/// so its first hour is the hour it was fetched, not "now": yesterday's first hour must not give today's advice.
int nowIndex(List<Hour> hours, DateTime now) {
  final i = hours.lastIndexWhere((h) => !h.time.isAfter(now));
  if (i < 0) { // before the first hour: a phone clock up to 10 min slow at the hour turn still means that hour
    return hours.isNotEmpty && !hours.first.time.isAfter(now.add(const Duration(minutes: 10))) ? 0 : -1;
  }
  return now.difference(hours[i].time) < const Duration(hours: 1) ? i : -1;
}

/// Places in Bangladesh matching what the farmer typed (Bangla or English).
Future<List<Place>> searchPlaces(String query, {String lang = 'bn', http.Client? client}) async {
  final u = Uri.https('geocoding-api.open-meteo.com', '/v1/search',
      {'name': query.trim(), 'count': '8', 'language': lang, 'format': 'json', 'countryCode': 'BD'});
  final r = await (client ?? http.Client()).get(u).timeout(const Duration(seconds: 12));
  if (r.statusCode != 200) throw http.ClientException('geocoding ${r.statusCode}', u);
  final results = (jsonDecode(r.body) as Map<String, dynamic>)['results'] as List? ?? const [];
  return [
    for (final x in results.cast<Map<String, dynamic>>())
      Place([x['name'], if (x['admin2'] != null && x['admin2'] != x['name']) x['admin2']].join(', '),
          (x['latitude'] as num).toDouble(), (x['longitude'] as num).toDouble()),
  ];
}

/// The raw forecast JSON (kept as text so the last one can be shown offline).
Future<String> fetchForecastJson(Place p, {http.Client? client}) async {
  final u = Uri.https('api.open-meteo.com', '/v1/forecast', {
    'latitude': p.lat.toStringAsFixed(3),
    'longitude': p.lon.toStringAsFixed(3),
    'current': 'temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m',
    'hourly': 'temperature_2m,relative_humidity_2m,precipitation_probability,precipitation,wind_speed_10m,weather_code',
    'daily': 'temperature_2m_max,temperature_2m_min',
    'timezone': 'Asia/Dhaka',
    'forecast_days': '2',
  });
  final r = await (client ?? http.Client()).get(u).timeout(const Duration(seconds: 12));
  if (r.statusCode != 200) throw http.ClientException('forecast ${r.statusCode}', u);
  return r.body;
}
