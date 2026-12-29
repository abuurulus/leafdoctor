/// Today's weather for the farmer's area and whether now is a good time to spray.
library;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/l10n.dart';
import '../core/weather.dart';
import '../main.dart';
import 'theme.dart';

class WeatherCard extends StatelessWidget {
  const WeatherCard({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final l = s.lang;
    final w = s.weather;
    if (s.place == null || w == null) {
      final p = s.place; // set but no forecast: none fetched yet for it (offline, or the fetch failed)
      return Card(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          leading: const CircleAvatar(backgroundColor: Palette.sky, child: Icon(Icons.wb_sunny_outlined, color: Colors.white)),
          title: Text(p == null ? tr('set_place', l) : p.name.split(',').first, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(tr(p == null ? 'set_place_sub' : 'weather_none', l)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => pickPlace(context),
        ),
      );
    }
    final now = s.now();
    final i = nowIndex(w.hours, now); // -1: the kept forecast no longer covers now, so no numbers and no advice
    final spray = i < 0 ? null : sprayCheck(w.hours, i);
    final next = spray == null || spray.rating == Spray.good ? null : nextGoodHour(w.hours, from: i + 1);
    final rainSoon = w.hours.skip(i < 0 ? 0 : i).take(6).fold<double>(0, (m, h) => h.rainChance > m ? h.rainChance : m);
    // a kept forecast shows this hour, not the hour it was fetched in (in that first hour: the current values)
    final h = i > 0 ? w.hours[i] : null;
    final temp = h?.temp ?? w.temp, wind = h?.wind ?? w.wind, humidity = h?.humidity ?? w.humidity;
    final code = h?.code ?? w.code;
    final day = w.dayOf(now);
    final (sprayColor, sprayKey) = switch (spray?.rating) {
      Spray.good => (Palette.paddy, 'spray_good'), // healthy-green fails 4.5:1 on its own tint
      Spray.fair => (Palette.unsure, 'spray_fair'),
      _ => (Palette.disease, 'spray_bad'),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // large text on a small phone: a long area name shortens, and the spray chip wraps under its label
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(tr('weather', l), style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Palette.paddy)),
            Flexible(
              child: TextButton.icon(
                onPressed: () => pickPlace(context),
                icon: const Icon(Icons.place_outlined, size: 18),
                label: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 160),
                    child: Text(s.place!.name.split(',').first, overflow: TextOverflow.ellipsis)),
              ),
            ),
          ]),
          // a kept forecast that ends before now: its numbers are days old, not today's
          if (i < 0)
            Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(tr('weather_old', l)))
          else ...[
            Row(children: [
              Icon(_icon(code), size: 40, color: Palette.sky),
              const SizedBox(width: 12),
              Text(digits('${temp.round()}°', l), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700, height: 1)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(weatherText(code, l), style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (day != null)
                    Text(digits('${day.max.round()}° / ${day.min.round()}°', l),
                        style: const TextStyle(color: Palette.soil, fontSize: 14)),
                ]),
              ),
            ]),
            const SizedBox(height: 6),
            Text('${tr('rain_chance', l)} ${digits('${rainSoon.round()}%', l)}  ·  '
                '${tr('wind', l)} ${digits(wind.round(), l)} ${l == 'bn' ? 'কিমি/ঘ' : 'km/h'}  ·  '
                '${tr('humidity', l)} ${digits('${humidity.round()}%', l)}',
                style: const TextStyle(fontSize: 14, color: Palette.soil)),
          ],
          if (spray != null) ...[
            const Divider(height: 20),
            Row(children: [
              Icon(Icons.water_drop_outlined, color: sprayColor),
              const SizedBox(width: 8),
              Expanded(
                child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('${tr('spray', l)}: ', style: const TextStyle(fontWeight: FontWeight.w600)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                    decoration: BoxDecoration(color: sprayColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                    child: Text(tr(sprayKey, l), style: TextStyle(color: sprayColor, fontWeight: FontWeight.w700)),
                  ),
                ]),
              ),
            ]),
            if (spray.reasons.isNotEmpty || next != null) ...[
              const SizedBox(height: 4),
              Text([
                if (spray.reasons.isNotEmpty) spray.reasons.map((r) => tr(r, l)).join(', '),
                if (spray.rating != Spray.good)
                  next != null
                      ? tr('next_good', l).replaceAll('{time}', _when(next.time, now, l))
                      // where the data ends: a kept forecast may end tonight, a fresh one tomorrow night
                      : tr(_days(w.hours.last.time, now) <= 0 ? 'no_good_today' : 'no_good_2days', l),
              ].join(' — '), style: const TextStyle(fontSize: 14)),
            ],
          ],
          const SizedBox(height: 6),
          // a phone clock a little behind Open-Meteo's must not say "updated tomorrow"
          dataCredit(l, lead: '${tr('updated', l).replaceAll('{time}', _when(w.at.isAfter(now) ? now : w.at, now, l))} ·'),
          if (spray != null) Text(tr('spray_by_app', l), style: _small), // CC BY: say what we derived from their data
        ]),
      ),
    );
  }

  static IconData _icon(int code) => switch (code) {
        0 || 1 => Icons.wb_sunny_outlined,
        2 || 3 => Icons.cloud_outlined,
        45 || 48 => Icons.foggy,
        >= 95 => Icons.thunderstorm_outlined,
        >= 51 => Icons.water_drop_outlined,
        _ => Icons.cloud_outlined,
      };

  /// Calendar days from [now] to [t], on UTC dates: a phone abroad has 23 h daylight-saving days, which
  /// inDays reads as 0.
  static int _days(DateTime t, DateTime now) =>
      DateTime.utc(t.year, t.month, t.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;

  /// "সকাল ৮টা" today, "আগামীকাল সকাল ৮টা", "গতকাল রাত ৯টা" (a kept forecast), otherwise with the date.
  static String _when(DateTime t, DateTime now, String l) {
    final day = switch (_days(t, now)) {
      0 => '',
      1 => l == 'bn' ? 'আগামীকাল ' : 'tomorrow ',
      -1 => l == 'bn' ? 'গতকাল ' : 'yesterday ',
      _ => '${digits('${t.day}/${t.month}', l)} ',
    };
    return '$day${clock(t, l)}';
  }
}

const _small = TextStyle(fontSize: 12, color: Palette.soil);

/// Open-Meteo's forecast and the place names (GeoNames, served by Open-Meteo) are CC BY 4.0, whose terms ask
/// for a link next to wherever their data is shown: the weather card and the area search.
/// Each label is part of its link's text: one Text per piece wraps by itself (large system fonts, narrow
/// dialogs), so a label never parts from its link and nothing can overflow.
Widget dataCredit(String l, {String lead = ''}) => Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (lead.isNotEmpty) Text(lead, style: _small),
      _Link('Open-Meteo.com', 'https://open-meteo.com/', label: tr('weather_credit', l)),
      _Link('GeoNames', 'https://www.geonames.org/', label: tr('places_credit', l)),
      const _Link('CC BY 4.0', 'https://creativecommons.org/licenses/by/4.0/'),
    ]);

class _Link extends StatelessWidget {
  const _Link(this.text, this.url, {this.label = ''});
  final String text, url, label;

  @override
  Widget build(BuildContext context) => Semantics(
        link: true,
        child: InkWell(
          onTap: () => launchUrl(Uri.parse(url)),
          child: Padding( // a bigger target than the 12 px text
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text.rich(TextSpan(children: [
              if (label.isNotEmpty) TextSpan(text: '$label '),
              TextSpan(text: text, style: const TextStyle(color: Palette.sky, decoration: TextDecoration.underline)),
            ]), style: _small),
          ),
        ),
      );
}

/// Search box for the farmer's district or upazila; saves the choice.
Future<void> pickPlace(BuildContext context) async {
  final s = AppScope.of(context);
  final p = await showDialog<Place>(context: context, builder: (_) => _PlaceDialog(lang: s.lang));
  if (p != null) await s.setPlace(p);
}

class _PlaceDialog extends StatefulWidget {
  const _PlaceDialog({required this.lang});
  final String lang;

  @override
  State<_PlaceDialog> createState() => _PlaceDialogState();
}

class _PlaceDialogState extends State<_PlaceDialog> {
  final _q = TextEditingController();
  List<Place>? _found;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    if (_q.text.trim().isEmpty || _busy) return;
    FocusScope.of(context).unfocus(); // the icon too, like the keyboard's search key: results need the room
    setState(() => _busy = true);
    List<Place>? found;
    String? error;
    try {
      found = await searchPlaces(_q.text, lang: widget.lang);
    } catch (_) {
      error = tr('needs_online', widget.lang);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _found = found;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lang;
    return AlertDialog(
      backgroundColor: Colors.white, // the default tinted surface leaves the 12 px links at 4.3:1, under 4.5:1
      title: Text(tr('set_place', l)),
      content: SizedBox(
        width: 360,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: _q,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: tr('place_hint', l),
              border: const OutlineInputBorder(),
              suffixIcon: _busy
                  ? const Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(strokeWidth: 2))
                  : IconButton(tooltip: tr('search', l), icon: const Icon(Icons.search), onPressed: _search),
            ),
          ),
          // everything under the search box scrolls: a small phone with the keyboard up has little height left
          Flexible(
            child: ListView(shrinkWrap: true, children: [
              if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!)),
              if (_found != null && _found!.isEmpty) Padding(padding: const EdgeInsets.only(top: 12), child: Text(tr('no_place', l))),
              for (final p in _found ?? const <Place>[])
                ListTile(leading: const Icon(Icons.place_outlined), title: Text(p.name),
                    onTap: () => Navigator.pop(context, p)),
              Padding(padding: const EdgeInsets.only(top: 12), child: dataCredit(l)),
            ]),
          ),
        ]),
      ),
    );
  }
}
