// Screenshots of the real screens at phone size, rendered headlessly with the bundled
// Bangla font. Regenerate: flutter test --update-goldens test/screens_test.dart
// (Emoji have no font in the test renderer and show as boxes; on a phone they render.)
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:leaf_doctor/core/api.dart';
import 'package:leaf_doctor/core/app_state.dart';
import 'package:leaf_doctor/core/history.dart';
import 'package:leaf_doctor/core/offline_model.dart';
import 'package:leaf_doctor/core/verdict.dart';
import 'package:leaf_doctor/core/weather.dart';
import 'package:leaf_doctor/main.dart';
import 'package:leaf_doctor/ui/capture_page.dart';
import 'package:leaf_doctor/ui/home_page.dart';
import 'package:leaf_doctor/ui/library_page.dart';
import 'package:leaf_doctor/ui/result_page.dart';
import 'package:leaf_doctor/ui/settings_page.dart';
import 'package:leaf_doctor/ui/weather_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'weather_test.dart' show forecastJson;

bool _fontsLoaded = false;

/// Fonts must be loaded inside a test's real-async zone, or the renderer keeps its box font.
Future<void> loadFonts(WidgetTester t) async {
  if (_fontsLoaded) return;
  await t.runAsync(() async {
    final hind = FontLoader('HindSiliguri');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      hind.addFont(rootBundle.load('assets/fonts/HindSiliguri-$w.ttf'));
    }
    await hind.load();
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  _fontsLoaded = true;
}

/// Answers with the boxes that the real detector found on test/fixtures/lesion.jpg (thesis/code/export_det.py).
class FixedLesions extends LesionFinder {
  FixedLesions([this.own]);
  final List<Lesion>? own; // other boxes on the same photo
  @override
  bool get ready => true;
  @override
  Future<(double, List<Lesion>)> find(Uint8List photo) async {
    final j = jsonDecode(File('test/fixtures/lesion.json').readAsStringSync()) as Map<String, dynamic>;
    final b = [for (final x in j['boxes'] as List) [for (final v in x as List) (v as num).toDouble()]];
    return (j['aspect'] as double, own ?? [for (final x in b) (score: x[0], x0: x[1], y0: x[2], x1: x[3], y1: x[4])]);
  }
}

Future<AppState> makeState(Directory dir,
    {String lang = 'bn', List<String> crops = const ['rice', 'potato', 'tomato', 'eggplant'], DateTime? at, DateTime Function()? clock,
    Future<String> Function(Place)? forecast, LeafApi? api, LesionFinder? lesions}) async {
  SharedPreferences.setMockInitialValues({'lang': lang, 'my_crops': crops});
  final s = AppState(history: History(dirPath: dir.path), clock: clock ?? (at == null ? null : () => at), forecast: forecast,
      apiFactory: api == null ? null : (_) => api, lesionFinder: lesions);
  await s.init(); // no model in assets and no server in tests: offline + unreachable
  s.knowledge.loadFrom({
    'helpline': {'number': '16123'},
    // the real crop names: with a model installed, the home screen lists the model's crops
    'crops': (jsonDecode(File('assets/knowledge/diseases.json').readAsStringSync()) as Map<String, dynamic>)['crops'],
    'diseases': {
      'rice__blast': {
        'name_bn': 'ধানের ব্লাস্ট রোগ', 'name_en': 'Rice blast',
        'what_bn': 'ছত্রাকজনিত রোগ; পাতায় চোখের মতো ধূসর দাগ, কিনারা বাদামি।',
        'steps_bn': ['আক্রান্ত জমিতে আপাতত ইউরিয়া সার দেবেন না', 'জমিতে পানি ধরে রাখুন', 'উপ-সহকারী কৃষি কর্মকর্তাকে দেখান'],
        'source': 'IRRI Rice Knowledge Bank (sample text for this screenshot)'
      }
    },
  });
  return s;
}

Future<void> pumpPhone(WidgetTester t, AppState s, Widget home) async {
  t.view.physicalSize = const Size(1080, 2340);
  t.view.devicePixelRatio = 3.0;
  addTearDown(t.view.reset);
  await loadFonts(t);
  await t.pumpWidget(AppScope(state: s, child: Builder(builder: (context) {
    final app = LeafDoctorApp(key: const ValueKey('app'));
    return home is SizedBox ? app : MaterialApp(
      theme: (app.build(context) as MaterialApp).theme,
      supportedLocales: const [Locale('bn'), Locale('en')],
      localizationsDelegates: const [DefaultMaterialLocalizations.delegate, DefaultWidgetsLocalizations.delegate],
      debugShowCheckedModeBanner: false,
      home: home,
    );
  })));
  // bounded: a spinner or periodic timer would make pumpAndSettle wait forever
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// A server that holds each delete until the test lets it finish, or fails every one at once.
class _SlowServer extends LeafApi {
  _SlowServer() : super('http://test');
  final gates = <String, Completer<void>>{};
  Object? fail;
  @override
  Future<bool> reachable() async => false;
  @override
  Future<void> delete(String caseId, String key) async {
    if (fail != null) throw fail!;
    await (gates[caseId] ??= Completer<void>()).future;
  }
}

Record _checked(String id, {String? key}) => Record(id: id, accessKey: key, crop: 'rice', verdict: Verdict.notSure,
    top: const [Candidate('rice__blast', 0.4)], at: DateTime(2026, 12, 12, 9), offline: key == null,
    photoPaths: const [], pendingUpload: key == null);

/// Frames and real time in turns: a slide-out, a snack bar, and History's file write all get to finish.
/// Lets file and server work finish; with [done] it waits for that result (at most 100 rounds), because a busy PC writes slowly.
Future<void> _settle(WidgetTester t, [bool Function()? done]) async {
  for (var i = 0; done == null ? i < 12 : i < 100 && !done(); i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _openHistory(WidgetTester t) async {
  await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('আগের পরীক্ষা')));
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('ld'));
  tearDown(() async => dir.delete(recursive: true));

  testWidgets('home, Bangla, with weather', (t) async {
    final s = await t.runAsync(() => makeState(dir, at: DateTime(2026, 12, 12, 9, 15)));
    // rain likely 10:00-12:00, so at 09:15 it is "not now", good again from 13:00
    s!.place = const Place('গাজীপুর, Gazipur', 23.998, 90.422);
    s.weather = Forecast.parse(forecastJson(
        hours: [for (var i = 0; i < 48; i++) [24, 70, 6, i >= 10 && i <= 12 ? 60 : 10, 0]]));
    await pumpPhone(t, s, const SizedBox());
    expect(find.text('এখন নয়'), findsOneWidget);
    expect(find.textContaining('দুপুর ১টা'), findsOneWidget);
    for (final link in ['Open-Meteo.com', 'GeoNames', 'CC BY 4.0']) {
      expect(find.textContaining(link), findsOneWidget); // CC BY: a link next to their data
    }
    await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('goldens/home_bn.png'));
  });

  testWidgets('a forecast kept since yesterday advises for now, and says it is from yesterday', (t) async {
    // fetched 12 Dec 09:15 (dry then); now 13 Dec 10:30 with rain likely 10:00-12:00 today
    var now = DateTime(2026, 12, 13, 10, 30);
    final s = await t.runAsync(() => makeState(dir, clock: () => now));
    s!.place = const Place('গাজীপুর, Gazipur', 23.998, 90.422);
    s.weather = Forecast.parse(forecastJson(hours: [
      for (var i = 0; i < 48; i++) i == 34 ? [31, 55, 9, 60, 0, 61] : [24, 70, 6, i >= 34 && i <= 36 ? 60 : 10, 0]
    ]));
    await pumpPhone(t, s, const SizedBox());
    expect(find.text('এখন নয়'), findsOneWidget); // the first kept hour (12 Dec 09:00) would have said "good"
    expect(find.textContaining('ভালো সময়: দুপুর ১টা'), findsOneWidget); // today, so no "tomorrow"
    expect(find.textContaining('হালনাগাদ গতকাল সকাল ৯টা'), findsOneWidget);
    // the rest of the card is for now too, not for when it was fetched (24°, 70%, 27°/15°)
    expect(find.text('৩১°'), findsOneWidget);
    expect(find.textContaining('আর্দ্রতা ৫৫%'), findsOneWidget);
    expect(find.text('২৬° / ১৪°'), findsOneWidget); // today's highest and lowest: the forecast's second day
    now = DateTime(2026, 12, 13, 19); // night, and the kept forecast ends at 23:00 tonight
    await t.runAsync(() => s.setPrefs(lang: 'bn')); // any redraw
    await t.pump();
    // where the data ends, as a day: "until 11 pm" would read as "good at 11 pm", which is night
    expect(find.textContaining('আজ আর ভালো সময় নেই'), findsOneWidget);
  });

  testWidgets('day words: "tomorrow" late at night, "yesterday" just after midnight', (t) async {
    var now = DateTime(2026, 12, 12, 23, 30); // the forecast was fetched at 23:15
    final s = await t.runAsync(() => makeState(dir, clock: () => now));
    s!.place = const Place('গাজীপুর, Gazipur', 23.998, 90.422);
    s.weather = Forecast.parse(forecastJson(now: '2026-12-12T23:15'));
    await pumpPhone(t, s, const SizedBox());
    expect(find.textContaining('ভালো সময়: আগামীকাল সকাল ৬টা'), findsOneWidget); // under 24 h away, still tomorrow
    expect(find.textContaining('হালনাগাদ রাত ১১টা'), findsOneWidget);
    now = DateTime(2026, 12, 13, 0, 30);
    await t.runAsync(() => s.setPrefs(lang: 'bn')); // any redraw
    await t.pump();
    expect(find.textContaining('ভালো সময়: সকাল ৬টা'), findsOneWidget); // today now
    expect(find.textContaining('হালনাগাদ গতকাল রাত ১১টা'), findsOneWidget); // 75 min ago, but yesterday
    // fetched at Open-Meteo's midnight by a phone whose clock is 2 minutes behind: not "updated tomorrow"
    s.weather = Forecast.parse(forecastJson(now: '2026-12-13T00:00'));
    now = DateTime(2026, 12, 12, 23, 58);
    await t.runAsync(() => s.setPrefs(lang: 'bn'));
    await t.pump();
    expect(find.textContaining('হালনাগাদ রাত ১১টা'), findsOneWidget);
  });

  testWidgets("a new area never shows the old area's weather, even when its own cannot be fetched", (t) async {
    final s = await t.runAsync(() => makeState(dir, at: DateTime(2026, 12, 12, 9, 15)));
    s!.place = const Place('গাজীপুর, Gazipur', 23.998, 90.422);
    s.weather = Forecast.parse(forecastJson());
    await pumpPhone(t, s, const SizedBox());
    expect(find.text('ভালো সময়'), findsOneWidget);
    await t.runAsync(() => s.setPlace(const Place('সিলেট, Sylhet', 24.9, 91.87))); // the test network refuses
    await t.pump();
    expect(find.text('সিলেট'), findsOneWidget);
    expect(find.text('আবহাওয়া পাওয়া যায়নি — নিচে টেনে আবার চেষ্টা করুন'), findsOneWidget);
    expect(find.text('ভালো সময়'), findsNothing);
    expect(s.district, 'সিলেট, Sylhet');
  });

  testWidgets('a check whose server copy cannot be deleted stays in History, with the reason', (t) async {
    final s = await t.runAsync(() => makeState(dir)); // the test network refuses: offline
    await t.runAsync(() => s!.history.add(Record(id: 'c9', accessKey: 'k', crop: 'rice', verdict: Verdict.notSure,
        top: const [Candidate('rice__blast', 0.4)], at: DateTime(2026, 12, 12, 9), offline: false, photoPaths: const [])));
    await pumpPhone(t, s!, const SizedBox());
    await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('আগের পরীক্ষা')));
    await t.pump(const Duration(milliseconds: 300));
    await t.drag(find.byType(Dismissible), const Offset(-600, 0));
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50))); // the connection re-check
      await t.pump(const Duration(milliseconds: 100));
    }
    // the test network answers 400: the server is reachable but did not delete it
    expect(find.text('মোছা হয়নি — সার্ভার সাড়া দিচ্ছে না, একটু পরে আবার চেষ্টা করুন'), findsOneWidget);
    expect(s.history.items.map((r) => r.id), ['c9']); // its key is the only way to delete the server copy later
    expect(find.byType(HistoryTile), findsOneWidget);
  });

  testWidgets('Past checks says how to delete, and TalkBack can delete without a swipe', (t) async {
    final sem = t.ensureSemantics();
    final s = await t.runAsync(() => makeState(dir));
    await t.runAsync(() => s!.history.add(Record(id: 'local-1', crop: 'rice', verdict: Verdict.notSure,
        top: const [Candidate('rice__blast', 0.4)], at: DateTime(2026, 12, 12, 9), offline: true,
        photoPaths: const [], pendingUpload: true))); // never sent: nothing to delete on the server
    await pumpPhone(t, s!, const SizedBox());
    await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('আগের পরীক্ষা')));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('মুছতে পরীক্ষাটি বাঁ দিকে সরান'), findsOneWidget);
    final node = t.getSemantics(find.ancestor(of: find.byType(HistoryTile), matching: find.byType(Semantics)).first);
    final delete = CustomSemanticsAction.getIdentifier(const CustomSemanticsAction(label: 'মুছে ফেলুন'));
    expect(node.getSemanticsData().customSemanticsActionIds, contains(delete));
    node.owner!.performAction(node.id, SemanticsAction.customAction, delete);
    for (var i = 0; i < 40 && find.byType(HistoryTile).evaluate().isNotEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20))); // History's file write
      await t.pump();
    }
    expect(s.history.items, isEmpty);
    expect(find.byType(HistoryTile), findsNothing);
    sem.dispose();
  });

  testWidgets('back in front a day later with no network, the card advises for now', (t) async {
    var now = DateTime(2026, 12, 12, 9, 15);
    final fetch = Completer<String>(); // no signal: the fetch hangs until its 12 s timeout
    final s = await t.runAsync(() => makeState(dir, clock: () => now, forecast: (_) => fetch.future));
    s!.place = const Place('গাজীপুর, Gazipur', 23.998, 90.422);
    s.weather = Forecast.parse(forecastJson( // rain likely 13 Dec 10:00-12:00
        hours: [for (var i = 0; i < 48; i++) [24, 70, 6, i >= 34 && i <= 36 ? 60 : 10, 0]]));
    await pumpPhone(t, s, const SizedBox());
    expect(find.text('ভালো সময়'), findsOneWidget);
    now = DateTime(2026, 12, 13, 10, 30);
    for (final st in [AppLifecycleState.paused, AppLifecycleState.resumed]) { // what the phone sends
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(
          'flutter/lifecycle', const StringCodec().encodeMessage(st.toString()), (_) {});
    }
    await t.pump();
    expect(find.text('এখন নয়'), findsOneWidget); // redrawn at once, while the fetch still hangs
    fetch.completeError(Exception('timeout'));
    await t.pump();
    expect(find.text('এখন নয়'), findsOneWidget);
  });

  testWidgets('no good hour in the whole forecast: says so for today and tomorrow, not "until 11 pm"', (t) async {
    final s = await t.runAsync(() => makeState(dir, at: DateTime(2026, 12, 12, 9, 15)));
    s!.place = const Place('গাজীপুর, Gazipur', 23.998, 90.422);
    s.weather = Forecast.parse(forecastJson(hours: [for (var i = 0; i < 48; i++) [24, 70, 6, 80, 2]]));
    await pumpPhone(t, s, const SizedBox());
    expect(find.text('এখন নয়'), findsOneWidget);
    expect(find.textContaining('আজ ও আগামীকাল ভালো সময় নেই'), findsOneWidget);
  });

  testWidgets('a forecast older than its 2 days shows none of its old numbers and no spray advice', (t) async {
    final s = await t.runAsync(() => makeState(dir, at: DateTime(2026, 12, 15, 9)));
    s!.place = const Place('গাজীপুর, Gazipur', 23.998, 90.422);
    s.weather = Forecast.parse(forecastJson());
    await pumpPhone(t, s, const SizedBox());
    expect(find.textContaining('স্প্রে করার জন্য'), findsNothing);
    expect(find.textContaining('স্প্রের পরামর্শ'), findsNothing); // nor the line saying the advice is ours
    expect(find.textContaining('হালনাগাদ ১২/১২ সকাল ৯টা'), findsOneWidget);
    expect(find.text('পূর্বাভাসটি পুরোনো — নতুনটি পেতে ইন্টারনেট চালু করে নিচে টানুন'), findsOneWidget);
    expect(find.textContaining('°'), findsNothing); // a 3-day-old temperature is not today's
    expect(find.textContaining('বৃষ্টি '), findsNothing); // nor its rain chance
  });

  testWidgets('the weather card fits a small phone in large text: a long area name, and the widest spray chip', (t) async {
    final s = await t.runAsync(() => makeState(dir, at: DateTime(2026, 12, 12, 9, 15)));
    s!.place = const Place('Chapai Nawabganj, Rajshahi Division', 24.6, 88.27);
    // 35% rain at noon, within 5 hours: "fair", the widest chip
    s.weather = Forecast.parse(forecastJson(hours: [for (var i = 0; i < 48; i++) [24, 70, 6, i == 12 ? 35 : 10, 0]]));
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpPhone(t, s, const SizedBox());
    t.view.physicalSize = const Size(960, 1704); // 320 x 568 dp
    await t.pump();
    // below the fold on so small a screen: scrolled to, so it is built and laid out at this size
    await t.scrollUntilVisible(find.text('মোটামুটি'), 150,
        scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first);
    expect(find.text('মোটামুটি'), findsOneWidget);
    expect(find.textContaining('Chapai'), findsOneWidget); // shortened, not pushed off the card (an overflow fails the test)
  });

  testWidgets('two checks swiped one after the other: the second still leaves when the first finishes first', (t) async {
    final api = _SlowServer();
    final s = await t.runAsync(() => makeState(dir, api: api));
    await t.runAsync(() async {
      await s!.history.add(_checked('c2', key: 'k'));
      await s.history.add(_checked('c1', key: 'k')); // on top
    });
    await pumpPhone(t, s!, const SizedBox());
    await _openHistory(t);
    await t.drag(find.byKey(const ValueKey('c1')), const Offset(-600, 0));
    await t.pump(const Duration(milliseconds: 300));
    await t.drag(find.byKey(const ValueKey('c2')), const Offset(-600, 0));
    await t.pump(const Duration(milliseconds: 300)); // both wait for the server
    expect(find.text('মুছে ফেলা হচ্ছে…'), findsOneWidget);
    int tiles() => find.byType(HistoryTile).evaluate().length;
    api.gates['c1']!.complete();
    await _settle(t, () => tiles() < 2);
    expect(find.byType(HistoryTile), findsOneWidget);
    api.gates['c2']!.complete();
    await _settle(t, () => tiles() < 1);
    await _settle(t); // the message leaves too
    expect(s.history.items, isEmpty);
    expect(find.byType(HistoryTile), findsNothing);
    expect(find.text('মুছে ফেলা হচ্ছে…'), findsNothing);
  });

  testWidgets('a failed delete says why at once, and "Deleting…" never stays up after its delete', (t) async {
    final api = _SlowServer()..fail = http.ClientException('no network');
    final s = await t.runAsync(() => makeState(dir, api: api));
    await t.runAsync(() async {
      await s!.history.add(_checked('c2', key: 'k'));
      await s.history.add(_checked('c1', key: 'k'));
    });
    await pumpPhone(t, s!, const SizedBox());
    await _openHistory(t);
    const why = 'মোছা হয়নি — ইন্টারনেট চালু করে আবার চেষ্টা করুন';
    await t.drag(find.byKey(const ValueKey('c1')), const Offset(-600, 0));
    await _settle(t);
    expect(find.text(why), findsOneWidget);
    await t.drag(find.byKey(const ValueKey('c2')), const Offset(-600, 0)); // while the first message is still up
    await _settle(t);
    expect(find.text('মুছে ফেলা হচ্ছে…'), findsNothing);
    expect(find.text(why), findsOneWidget);
    await t.pump(const Duration(seconds: 5));
    expect(find.text('মুছে ফেলা হচ্ছে…'), findsNothing);
    expect(find.byType(HistoryTile), findsNWidgets(2)); // both kept: their keys are still needed
  });

  testWidgets('deleting a check never sent leaves the "Deleting…" of another check still waiting', (t) async {
    final api = _SlowServer();
    final s = await t.runAsync(() => makeState(dir, api: api));
    await t.runAsync(() async {
      await s!.history.add(_checked('local-1'));
      await s.history.add(_checked('c1', key: 'k')); // on top
    });
    await pumpPhone(t, s!, const SizedBox());
    await _openHistory(t);
    await t.drag(find.byKey(const ValueKey('c1')), const Offset(-600, 0));
    await t.pump(const Duration(milliseconds: 300));
    await t.drag(find.byKey(const ValueKey('local-1')), const Offset(-600, 0));
    await _settle(t);
    expect(s.history.items.map((r) => r.id), ['c1']);
    expect(find.text('মুছে ফেলা হচ্ছে…'), findsOneWidget); // c1 is still being deleted
    api.gates['c1']!.complete();
    await _settle(t);
    expect(s.history.items, isEmpty);
    expect(find.text('মুছে ফেলা হচ্ছে…'), findsNothing);
  });

  testWidgets('area search fits a small phone: the whole hint, then the keyboard up and large text', (t) async {
    final s = await t.runAsync(() => makeState(dir));
    await pumpPhone(t, s!, Builder(builder: (c) => TextButton(onPressed: () => pickPlace(c), child: const Text('open'))));
    t.view.physicalSize = const Size(960, 1704); // 320 x 568 dp
    await t.tap(find.text('open'));
    await t.pump(const Duration(milliseconds: 300));
    // the dialog's only typing instruction is whole, not cut with an ellipsis
    expect(t.renderObject<RenderParagraph>(find.text('জেলা/উপজেলা')).didExceedMaxLines, isFalse);
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    t.view.viewInsets = const FakeViewPadding(bottom: 780); // keyboard: 260 dp
    await t.pump();
    await t.enterText(find.byType(TextField), 'xyz');
    await t.tap(find.byIcon(Icons.search)); // the icon, not the keyboard key: it must close the keyboard too
    await t.pump();
    expect(t.testTextInput.isVisible, isFalse);
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50))); // the refused request
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('এর জন্য ইন্টারনেট দরকার'), findsOneWidget); // the test network refuses: the error state
    expect(t.takeException(), isNull); // no overflow with message + credit under the box
  });

  testWidgets('area search credits where place names come from', (t) async {
    final s = await t.runAsync(() => makeState(dir, lang: 'en'));
    await pumpPhone(t, s!, Builder(builder: (c) => TextButton(onPressed: () => pickPlace(c), child: const Text('open'))));
    await t.tap(find.text('open'));
    await t.pump(const Duration(milliseconds: 300));
    // whole on a 360 dp phone, not cut with an ellipsis
    expect(t.renderObject<RenderParagraph>(find.text('District or upazila')).didExceedMaxLines, isFalse);
    for (final link in ['Open-Meteo.com', 'GeoNames', 'CC BY 4.0']) {
      expect(find.textContaining(link), findsOneWidget);
    }
  });

  testWidgets('settings credits the source of the area name', (t) async {
    final s = await t.runAsync(() => makeState(dir, lang: 'en'));
    s!.place = const Place('Gazipur, Gazipur District', 23.998, 90.422);
    await pumpPhone(t, s, const SettingsPage());
    await t.scrollUntilVisible(find.text('CC BY 4.0'), 300, scrollable: find.byType(Scrollable).first);
    for (final link in ['Open-Meteo.com', 'GeoNames', 'CC BY 4.0']) {
      expect(find.textContaining(link), findsOneWidget);
    }
  });

  testWidgets('credit line never overflows: 2x system text in a box narrower than any dialog', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    for (final width in [180.0, 256.0]) {
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: SizedBox(width: width,
          child: dataCredit('bn', lead: 'হালনাগাদ ভোর ৫টা ·'))))));
      expect(t.takeException(), isNull);
      expect(find.textContaining('Open-Meteo.com'), findsOneWidget);
    }
  });

  testWidgets('wrong crop: no percentages, they are scaled inside the named crop', (t) async {
    final s = await t.runAsync(() => makeState(dir, lang: 'en'));
    final r = Record(id: 'c1', crop: 'rice', verdict: Verdict.wrongCrop, top: const [Candidate('rice__blast', 0.9)],
        at: DateTime(2026, 9, 27), offline: false, photoPaths: const []);
    await pumpPhone(t, s!, ResultPage(record: r));
    expect(find.text('Possible problems'), findsOneWidget);
    expect(find.text('Rice blast'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);
  });

  testWidgets('first start: pick your crops, Bangla', (t) async {
    final s = await t.runAsync(() => makeState(dir, crops: const []));
    await pumpPhone(t, s!, const SizedBox());
    expect(find.text('আপনি কোন কোন ফসল চাষ করেন?'), findsOneWidget);
    await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('goldens/pick_crops_bn.png'));
  });

  testWidgets('capture, Bangla', (t) async {
    final s = await t.runAsync(() => makeState(dir));
    await pumpPhone(t, s!, const CapturePage(crop: 'rice'));
    await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('goldens/capture_bn.png'));
  });

  testWidgets('result: disease, Bangla', (t) async {
    final s = await t.runAsync(() => makeState(dir));
    final r = Record(id: 'c1', accessKey: 'k', crop: 'rice', verdict: Verdict.disease,
        top: const [Candidate('rice__blast', 0.87), Candidate('rice__brown_spot', 0.08), Candidate('rice__healthy', 0.03)],
        at: DateTime(2026, 9, 27), offline: false, photoPaths: const []);
    await pumpPhone(t, s!, ResultPage(record: r));
    await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('goldens/result_disease_bn.png'));
  });

  testWidgets('result: boxes around the damaged spots, only for a diseased rice leaf', (t) async {
    final s = await t.runAsync(() => makeState(dir, lesions: FixedLesions()));
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('flutter_tts'), (_) async => 1); // the page stops the voice when it closes
    final boxes = find.byWidgetPredicate((w) => w.key is ValueKey<Lesion>);
    Future<void> show(Verdict v) async {
      await pumpPhone(t, s!, ResultPage(key: ValueKey(v), record: Record(id: 'c2', crop: 'rice', verdict: v, top: const [Candidate('rice__blast', 0.87)],
          at: DateTime(2026, 9, 27), offline: true, photoPaths: const ['test/fixtures/lesion.jpg'])));
      for (var i = 0; i < 15 || (i < 250 && v != Verdict.healthy && boxes.evaluate().isEmpty); i++) { // up to 10 s on a busy computer
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40))); // every step of reading the file runs outside the test clock
        await t.pump();
      }
    }

    await show(Verdict.healthy);
    expect(boxes, findsNothing);
    await show(Verdict.likely);
    expect(boxes, findsWidgets);
    await show(Verdict.disease);
    expect(boxes, findsWidgets);
    expect(find.textContaining('ক্ষতিগ্রস্ত জায়গা'), findsOneWidget);
    await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('goldens/result_lesions_bn.png'));
  });

  testWidgets('result: a box as high as the photo is shown whole', (t) async {
    final s = await t.runAsync(() => makeState(dir, lesions: FixedLesions(const [(score: 0.9, x0: 0.3, y0: 0.02, x1: 0.8, y1: 0.98)])));
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('flutter_tts'), (_) async => 1);
    final boxes = find.byWidgetPredicate((w) => w.key is ValueKey<Lesion>);
    await pumpPhone(t, s!, ResultPage(record: Record(id: 'c2', crop: 'rice', verdict: Verdict.disease, top: const [Candidate('rice__blast', 0.87)],
        at: DateTime(2026, 9, 27), offline: true, photoPaths: const ['test/fixtures/lesion.jpg'])));
    for (var i = 0; i < 250 && boxes.evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump();
    }
    final photo = t.getRect(find.byType(ClipRRect).first), b = t.getRect(boxes);
    expect(photo.contains(b.topLeft) && photo.contains(b.bottomRight), isTrue, reason: '$b in $photo');
  });

  testWidgets('result: probably, English', (t) async {
    final s = await t.runAsync(() => makeState(dir, lang: 'en'));
    s!.knowledge.loadFrom(jsonDecode(File('assets/knowledge/diseases.json').readAsStringSync()) as Map<String, dynamic>);
    final r = Record(id: 'c3', crop: 'rice', verdict: Verdict.likely,
        top: const [Candidate('rice__brown_spot', 0.63), Candidate('rice__tungro', 0.31), Candidate('rice__healthy', 0.04)],
        at: DateTime(2026, 12, 29), offline: true, photoPaths: const []);
    await pumpPhone(t, s, ResultPage(record: r));
    expect(find.text('Probably'), findsOneWidget);
    expect(find.textContaining('or Tungro'), findsOneWidget);
    expect(find.text('What it is'), findsOneWidget); // advice is given, unlike for "Not sure"
    await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('goldens/result_likely_en.png'));
  });

  testWidgets('result: not sure, offline, English', (t) async {
    final s = await t.runAsync(() => makeState(dir, lang: 'en'));
    final r = Record(id: 'local-1', crop: 'rice', verdict: Verdict.notSure,
        top: const [Candidate('rice__blast', 0.41), Candidate('rice__brown_spot', 0.33)],
        at: DateTime(2026, 9, 27), offline: true, photoPaths: const [], pendingUpload: true);
    await pumpPhone(t, s!, ResultPage(record: r));
    expect(find.text('Possible problems'), findsOneWidget);
    await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('goldens/result_notsure_en.png'));
  });

  testWidgets('library, Bangla, rice opened', (t) async {
    final s = await t.runAsync(() => makeState(dir));
    s!.knowledge.loadFrom(jsonDecode(File('assets/knowledge/diseases.json').readAsStringSync()) as Map<String, dynamic>);
    await pumpPhone(t, s, const LibraryPage());
    await t.tap(find.text('ধান'));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('goldens/library_bn.png'));
  });

  testWidgets('disease page, Bangla', (t) async {
    final s = await t.runAsync(() => makeState(dir));
    s!.knowledge.loadFrom(jsonDecode(File('assets/knowledge/diseases.json').readAsStringSync()) as Map<String, dynamic>);
    await pumpPhone(t, s, const DiseasePage(crop: 'rice', label: 'rice__blast'));
    await expectLater(find.byType(MaterialApp).first, matchesGoldenFile('goldens/disease_blast_bn.png'));
  });
}
