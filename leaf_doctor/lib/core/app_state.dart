/// Wires the pieces together: server first, the phone's own model when there is no signal,
/// and offline answers re-checked by the server once the signal is back.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'history.dart';
import 'knowledge.dart';
import 'offline_model.dart' if (dart.library.js_interop) 'offline_model_web.dart';
import 'preprocess.dart';
import 'verdict.dart';
import 'weather.dart';

class Outcome {
  final Record record;
  final Map<String, dynamic>? serverAdvice;
  const Outcome(this.record, this.serverAdvice);
}

class AppState extends ChangeNotifier {
  AppState({LeafApi Function(String url)? apiFactory, History? history, OfflineModel? model, OfflineModel? riceModel, LesionFinder? lesionFinder, DateTime Function()? clock,
      Future<String> Function(Place)? forecast})
      : _apiFactory = apiFactory ?? ((u) => LeafApi(u)),
        history = history ?? History(),
        offline = model ?? OfflineModel(),
        rice = riceModel ?? RiceModel(),
        lesions = lesionFinder ?? LesionFinder(),
        now = clock ?? (() => dhakaTime(DateTime.now())),
        _forecast = forecast ?? fetchForecastJson;

  final Future<String> Function(Place) _forecast; // tests hold it open or answer per area

  /// "Now" in Bangladesh time, the forecast's clock; tests set it.
  final DateTime Function() now;

  final LeafApi Function(String) _apiFactory;
  final History history;
  final OfflineModel offline;

  /// Answers every rice check, with or without signal: on our rice test photos it is far better than the general model.
  final OfflineModel rice;

  /// Shows where a rice leaf is damaged; the name of the disease comes from [rice].
  final LesionFinder lesions;

  /// The damaged spots of the leaf in front: width divided by height of the photo, and the boxes.
  Future<(double, List<Lesion>)> damage(Uint8List photo) async {
    final (shape, boxes) = await lesions.find(photo);
    final leaf = rice.ready ? await rice.leafMap(photo) : null;
    return (shape, leaf == null ? boxes : onFront(boxes, leaf));
  }
  final Knowledge knowledge = Knowledge();

  /// Release APK: built with --dart-define=LEAF_SERVER=https://...; web: the site that served the app;
  /// otherwise 10.0.2.2, the PC as seen from the Android emulator (set a real address in Settings).
  static const _builtServer = String.fromEnvironment('LEAF_SERVER');
  static String get defaultServer =>
      _builtServer.isNotEmpty ? _builtServer : kIsWeb ? Uri.base.origin : 'http://10.0.2.2:8000';
  String lang = 'bn';
  String serverUrl = defaultServer;
  String district = '';
  bool online = false;
  bool offlineReady = false;
  bool ready = false; // settings and texts loaded; the first screen can be chosen
  List<String> myCrops = const []; // the farmer's crops, picked once (Plantix-style)
  String? crop; // the crop chosen on the home screen; null = "not sure"
  Place? place;
  Forecast? weather;
  LeafApi get api => _apiFactory(serverUrl);

  List<String> _serverCrops = const [];

  /// Crops the model that will answer knows: the server's when online, the phone's when offline; the
  /// knowledge file's list only when neither is known yet. Ordered as in the knowledge file.
  List<String> get crops {
    final fromModel = online && _serverCrops.isNotEmpty
        ? _serverCrops.toSet()
        : offlineReady ? offline.labels.map(cropOf).toSet() : <String>{};
    final order = knowledge.cropOrder;
    final all = fromModel.isNotEmpty ? fromModel : order.toSet();
    return [...order.where(all.contains), ...all.where((c) => !order.contains(c))];
  }

  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    lang = p.getString('lang') ?? 'bn';
    serverUrl = p.getString('server') ?? defaultServer;
    district = p.getString('district') ?? '';
    myCrops = p.getStringList('my_crops') ?? const [];
    crop = myCrops.firstOrNull;
    try {
      final pl = p.getString('place');
      if (pl != null) place = Place.fromJson(jsonDecode(pl) as Map<String, dynamic>);
      final w = p.getString('weather');
      if (w != null) weather = Forecast.parse(jsonDecode(w) as Map<String, dynamic>);
    } catch (_) {} // an unreadable cache is just no cache
    await Future.wait([knowledge.load(), history.load()]);
    ready = true;
    notifyListeners();
    offlineReady = await offline.load();
    await rice.load();
    await lesions.load();
    await Future.wait([refreshConnection(), refreshWeather()]);
  }

  Future<void> setMyCrops(List<String> crops) async {
    await (await SharedPreferences.getInstance()).setStringList('my_crops', myCrops = crops);
    if (!crops.contains(crop)) crop = crops.firstOrNull;
    notifyListeners();
  }

  void selectCrop(String? c) {
    crop = c;
    notifyListeners();
  }

  /// The area for the weather card; its name also tells the expert where the farmer is.
  Future<void> setPlace(Place p) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('place', jsonEncode(p.toJson()));
    await prefs.setString('district', district = p.name.trim());
    await prefs.remove('weather'); // the old area's forecast must never show under the new area's name
    place = p;
    weather = null;
    await refreshWeather(); // redraw after it, so a normal pick goes straight to the new area's weather
    notifyListeners();
  }

  Future<void> refreshWeather() async {
    final p = place;
    if (p == null) return;
    try {
      final body = await _forecast(p);
      if (!identical(place, p)) return; // another area was picked meanwhile; its own fetch fills the card
      weather = Forecast.parse(jsonDecode(body) as Map<String, dynamic>);
      await (await SharedPreferences.getInstance()).setString('weather', body);
      notifyListeners();
    } catch (e) {
      debugPrint('weather: $e'); // no signal: the last forecast stays, with its time shown
    }
  }

  /// Online means the server answers AND its crop list is known: without the list, a crop it does not know
  /// (see _forServer) would be sent and refused (422), and every check after that would fall back to offline.
  Future<void> refreshConnection() async {
    var ok = await api.reachable();
    if (ok) {
      try {
        _serverCrops = await api.crops();
      } catch (_) {
        ok = _serverCrops.isNotEmpty; // keep the last list if there is one
      }
    }
    online = ok;
    notifyListeners();
    if (online) unawaited(syncPending()); // not awaited: pull-to-refresh must not spin while photos upload
  }

  /// For a change made outside this class, e.g. a History row removed before its slide-out ended.
  void redraw() => notifyListeners();

  /// Back in front: a forecast over an hour old is fetched again. Picking a photo also leaves and resumes the
  /// app, so not on every resume.
  Future<void> refreshWeatherIfOld() async {
    notifyListeners(); // redraw first: the card picks the hour that holds now, without waiting for the fetch (12 s)
    final w = weather;
    if (w == null || now().difference(w.at) > const Duration(hours: 1)) await refreshWeather();
  }

  Future<void> setPrefs({String? lang, String? serverUrl, String? district}) async {
    final p = await SharedPreferences.getInstance();
    if (lang != null) await p.setString('lang', this.lang = lang);
    if (serverUrl != null) await p.setString('server', this.serverUrl = serverUrl.trim());
    if (district != null) await p.setString('district', this.district = district.trim());
    notifyListeners();
    if (serverUrl != null) await refreshConnection();
  }

  /// Server when reachable, otherwise the on-phone model. Throws if neither is available.
  Future<Outcome> diagnose(List<Uint8List> rawPhotos, String? crop) async {
    final photos = [for (final p in rawPhotos) await compute(_shrink, p)];
    final paths = [for (final p in photos) await history.keepPhoto(p)];
    crop = _forServer(crop);
    // made before sending: a send given up on here may still reach the server, and the resend of this check
    // then carries the same id, so the server answers with the case it already has instead of a second copy
    final id = 'local-${_newClientId()}';
    final onRice = crop == 'rice' && rice.ready;
    if (online && !onRice) {
      try {
        final a = await api.diagnose(photos, crop: crop, lang: lang, district: district, clientId: _clientId(id),
            limit: Duration(seconds: kIsWeb ? 90 : 10 + 15 * photos.length)); // a small server takes about 10 s for a photo; the web page has no model of its own
        final r = Record(id: a.caseId, accessKey: a.accessKey, crop: crop, verdict: a.verdict, top: a.top,
            at: DateTime.now(), offline: false, photoPaths: paths);
        await history.add(r);
        notifyListeners();
        return Outcome(r, a.advice);
      } catch (e) {
        debugPrint('server failed, falling back: $e');
        online = false;
        if (!offlineReady) { // the web app: no answer and no row to hold this id, so a copy that arrived goes
          await _keepToDelete(_clientId(id)!);
          unawaited(_dropServerCopies());
        }
      }
    }
    if (!onRice && !offlineReady) throw StateError('offline model unavailable');
    Future<Decision> ask(OfflineModel m) async => decide(m.labels, averageProbs([for (final p in photos) await m.probabilities(p)]),
        rejectBelow: m.config.rejectBelow, crop: crop, minCropMass: m.config.minCropMass, rejectByCrop: m.config.rejectByCrop,
        likelyFrom: m.config.likelyFrom, likelyByCrop: m.config.likelyByCrop);
    var d = await ask(onRice ? rice : offline);
    final looksRice = crop == null && rice.ready && cropOf(d.top.first.label) == 'rice';
    if (looksRice) d = await ask(rice);
    final r = Record(id: id, crop: crop, verdict: d.verdict,
        top: d.top, at: DateTime.now(), offline: true, photoPaths: paths, pendingUpload: !onRice && !looksRice); // the rice model's answer needs no second opinion
    await history.add(r);
    notifyListeners();
    return Outcome(r, null);
  }

  static Uint8List _shrink(Uint8List b) => shrinkForUpload(b);

  /// 128 random bits: with it the server hands back a case and its key, so it must not be guessable.
  static String _newClientId() {
    final r = Random.secure();
    return [for (var i = 0; i < 16; i++) r.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
  }

  /// Older offline checks are `local-<ms>`, guessable: they go without one, as before.
  static String? _clientId(String id) => RegExp(r'^local-([0-9a-f]{32})$').firstMatch(id)?.group(1);

  /// The server refuses (422) a crop its model does not know, e.g. "other vegetables" picked on the first
  /// screen before the server's list arrived; such a photo goes as "crop not named" instead.
  String? _forServer(String? c) => c != null && _serverCrops.isNotEmpty && !_serverCrops.contains(c) ? null : c;

  Future<void>? _syncing;

  /// Offline answers get a second opinion from the server once there is signal. One run at a time: app start,
  /// pull-to-refresh and a History swipe can each start one, and two runs would upload the same check twice.
  Future<void> syncPending() => _syncing ??= _syncPending().whenComplete(() => _syncing = null);

  Future<void> _syncPending() async {
    await _dropServerCopies();
    for (final r in history.pending) {
      try {
        final photos = [for (final p in r.photoPaths) await history.readPhoto(p)];
        if (photos.contains(null)) continue; // deleted meanwhile, or its photo is gone: nothing to send
        // no one is waiting for this answer, so a slow link (3 photos on 2G) gets longer than a check on screen
        final a = await api.diagnose([for (final p in photos) p!], crop: _forServer(r.crop), lang: lang,
            district: district, clientId: _clientId(r.id), limit: const Duration(seconds: 60));
        final kept = await history.replace(r.id, r.copyWith(id: a.caseId, accessKey: a.accessKey, verdict: a.verdict,
            top: a.top, offline: false, pendingUpload: false));
        if (kept) {
          notifyListeners(); // now, not after the run: a row still showing the old id would be deleted without its copy
        } else {
          await _keepToDelete('${a.caseId} ${a.accessKey}'); // swiped away while uploading: its new copy goes too
          await _dropServerCopies();
        }
      } on ApiException catch (e) {
        if (e.status != 410) break; // refused for now; try next time
        await history.remove(r.id); // deleted by the farmer, but the app closed before History was saved: finish it
      } catch (_) {
        break; // lost the signal again; try next time
      }
    }
    notifyListeners();
  }

  /// Before a check leaves History its server copy is deleted: the check's key is the only way to do that later.
  /// Null when the check can go: deleted now, or already gone (404: the server's disk was wiped, which a Render
  /// redeploy does), or no key: an answer that never came back (the phone gave up waiting) may still have left a
  /// copy, found by the check's client id, now or on a later sync (a check never sent costs one small request).
  /// Otherwise why not, as an l10n key; the check stays for a later try.
  Future<String?> deleteServerCopy(Record r) async {
    final key = r.accessKey;
    if (key != null) return _deleteOnServer(r.id, key);
    final c = _clientId(r.id);
    if (c != null) {
      await _keepToDelete(c);
      unawaited(_dropServerCopies());
    }
    return null;
  }

  /// Tried even when [online] is false: that flag can be stale (an earlier check fell back), only a request knows.
  Future<String?> _deleteOnServer(String id, String key) async {
    try {
      await api.delete(id, key);
      return null;
    } on ApiException catch (e) {
      return e.status == 404 ? null : 'delete_busy';
    } on TimeoutException {
      return 'delete_busy'; // e.g. a free server waking up
    } catch (_) {
      return 'delete_offline';
    }
  }

  static const _dropKey = 'server_copies_to_delete';

  /// Server copies of checks the farmer deleted, not deleted on the server yet: "id key" for a check swiped away
  /// while it uploaded, a client id alone for one whose answer never came back. Kept here and tried on every
  /// sync: with the check gone, this is the only place left to find its copy by. Saved before anything is tried:
  /// the app may be closed while a delete waits on a slow server.
  Future<void> _keepToDelete(String copy) async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_dropKey, {...?p.getStringList(_dropKey), copy}.toList());
  }

  Future<void>? _dropping;

  /// One run at a time (a sync and a History delete can each start one), and a copy kept while it runs is tried
  /// in it. A delete the server refuses stays for the next sync. With no signal, or a server still waking, the run
  /// stops: the rest would only wait out the same timeout.
  Future<void> _dropServerCopies() => _dropping ??= _dropRun().whenComplete(() => _dropping = null);

  Future<void> _dropRun() async {
    final prefs = await SharedPreferences.getInstance();
    final tried = <String>{};
    for (;;) {
      final e = prefs.getStringList(_dropKey)?.where((e) => !tried.contains(e)).firstOrNull;
      if (e == null) return;
      tried.add(e);
      final p = e.split(' ');
      try {
        await (p.length == 2 ? api.delete(p[0], p[1]) : api.forget(e));
      } on ApiException catch (x) {
        if (x.status != 404) continue; // 404: already gone, like a deleted one
      } catch (_) {
        return;
      }
      // the list as it is now, not as above: a check deleted meanwhile may have added its copy
      await prefs.setStringList(_dropKey, [...?prefs.getStringList(_dropKey)]..remove(e));
    }
  }

}
