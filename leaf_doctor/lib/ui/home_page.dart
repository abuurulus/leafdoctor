import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/history.dart';
import '../core/l10n.dart';
import '../core/verdict.dart';
import '../main.dart';
import 'capture_page.dart';
import 'crop_badge.dart';
import 'crop_picker_page.dart';
import 'history_page.dart';
import 'library_page.dart';
import 'result_page.dart';
import 'settings_page.dart';
import 'theme.dart';
import 'weather_card.dart';

/// Bottom tabs, like Plantix: home, disease library, past checks, settings.
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _tab = 0;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    // phones keep an app open for days: back in front, an old forecast is fetched again
    _life = AppLifecycleListener(onResume: () => AppScope.of(context).refreshWeatherIfOld());
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppScope.of(context).lang;
    return Scaffold(
      body: IndexedStack(index: _tab, children: const [HomePage(), LibraryPage(), HistoryPage(), SettingsPage()]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          NavigationDestination(icon: const Icon(Icons.home_outlined), selectedIcon: const Icon(Icons.home), label: tr('tab_home', l)),
          NavigationDestination(icon: const Icon(Icons.menu_book_outlined), selectedIcon: const Icon(Icons.menu_book),
              label: tr('tab_library', l)),
          NavigationDestination(icon: const Icon(Icons.history), label: tr('history', l)),
          NavigationDestination(icon: const Icon(Icons.settings_outlined), selectedIcon: const Icon(Icons.settings),
              label: tr('settings', l)),
        ],
      ),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final l = s.lang;
    return Scaffold(
      appBar: AppBar(title: Text(tr('app_title', l), style: const TextStyle(fontWeight: FontWeight.w700))),
      body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1000), child: RefreshIndicator(
        onRefresh: () => Future.wait([s.refreshConnection(), s.refreshWeather()]),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            const _MyCropsRow(),
            const SizedBox(height: 12),
            const _HealCard(),
            const SizedBox(height: 14),
            const WeatherCard(),
            const SizedBox(height: 14),
            Card(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                leading: const CircleAvatar(backgroundColor: Palette.jute, child: Icon(Icons.menu_book_outlined, color: Colors.white)),
                title: Text(tr('library', l), style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(tr('library_sub', l)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LibraryPage())),
              ),
            ),
            const SizedBox(height: 10),
            _HelplineCard(lang: l, number: (s.knowledge.helpline['number'] ?? '16123').toString()),
            if (s.history.items.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(tr('history', l), style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 6),
              for (final r in s.history.items.take(3)) HistoryTile(record: r),
            ],
            if (kIsWeb) ...[
              const SizedBox(height: 10),
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  leading: const CircleAvatar(backgroundColor: Palette.paddyDark, child: Icon(Icons.android, color: Colors.white)),
                  title: Text(tr('get_android_app', l), style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(tr('get_android_app_sub', l)),
                  // the server hosts the APK next to the web app (tools/make_deploy.py)
                  onTap: () => launchUrl(Uri.base.resolve('leaf-doctor.apk')),
                ),
              ),
            ],
          ],
        ),
      ))),
    );
  }
}

class _ConnectionChip extends StatelessWidget {
  const _ConnectionChip({required this.online, required this.offlineReady, required this.lang});
  final bool online, offlineReady;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final (icon, color, key) = online
        ? (Icons.cloud_done_outlined, Palette.paddy, 'online')
        : offlineReady
            ? (Icons.phone_android, Palette.unsure, 'offline')
            : (Icons.cloud_off_outlined, Palette.disease, 'no_model_offline');
    return Row(children: [
      Icon(icon, size: 20, color: color),
      const SizedBox(width: 6),
      Flexible(child: Text(tr(key, lang), style: TextStyle(color: color, fontWeight: FontWeight.w600))),
    ]);
  }
}

/// The farmer's own crops as round chips; the chosen one is what the photo will be checked as.
class _MyCropsRow extends StatelessWidget {
  const _MyCropsRow();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final l = s.lang;
    return SizedBox(
      height: 96,
      child: ListView(scrollDirection: Axis.horizontal, children: [
        for (final c in s.myCrops) _CropChip(crop: c, selected: s.crop == c, onTap: () => s.selectCrop(c)),
        _CropChip(crop: null, selected: s.crop == null, onTap: () => s.selectCrop(null)),
        _CropChip(
          icon: Icons.edit_outlined,
          label: tr('edit', l),
          onTap: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => CropPickerPage(initial: s.myCrops))),
        ),
      ]),
    );
  }
}

class _CropChip extends StatelessWidget {
  const _CropChip({this.crop, this.selected = false, required this.onTap, this.icon, this.label});
  final String? crop; // null (and no icon) = "I don't know the crop"
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final name = label ?? (crop == null ? tr('any_crop', s.lang) : s.knowledge.cropName(crop!, s.lang));
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: SizedBox(
        width: 76,
        child: Column(children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(shape: BoxShape.circle,
                border: Border.all(color: selected ? Palette.paddy : Colors.transparent, width: 2.5)),
            child: icon != null
                ? CircleAvatar(radius: 26, backgroundColor: Colors.white, child: Icon(icon, color: Palette.paddy))
                : CropBadge(crop: crop, radius: 26),
          ),
          const SizedBox(height: 4),
          FittedBox(fit: BoxFit.scaleDown, child: Text(name, maxLines: 1,
              style: TextStyle(fontSize: 14, fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? Palette.paddy : null))),
        ]),
      ),
    );
  }
}

/// The main action: three steps drawn out, then one big camera button for the chosen crop.
class _HealCard extends StatelessWidget {
  const _HealCard();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final l = s.lang;
    final crop = s.crop;
    Widget step(IconData i, String key) => Expanded(
          child: Column(children: [
            CircleAvatar(radius: 24, backgroundColor: Palette.leafTint, child: Icon(i, color: Palette.paddy)),
            const SizedBox(height: 6),
            Text(tr(key, l), textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, height: 1.3)),
          ]),
        );
    const arrow = Padding(padding: EdgeInsets.only(bottom: 26), child: Icon(Icons.arrow_forward, size: 18, color: Palette.jute));
    return KanthaBorder(
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('heal_title', l), style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Palette.paddy)),
          const SizedBox(height: 14),
          Row(children: [
            step(Icons.photo_camera_outlined, 'step_photo'),
            arrow,
            step(Icons.search, 'step_result'),
            arrow,
            step(Icons.healing_outlined, 'step_remedy'),
          ]),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CapturePage(crop: crop))),
            icon: const Icon(Icons.photo_camera),
            label: Text(crop == null
                ? tr('check_leaf', l)
                : tr('photo_of_crop', l).replaceAll('{crop}', s.knowledge.cropName(crop, l))),
          ),
          const SizedBox(height: 10),
          _ConnectionChip(online: s.online, offlineReady: s.offlineReady, lang: l),
        ]),
      ),
    );
  }
}

class _HelplineCard extends StatelessWidget {
  const _HelplineCard({required this.lang, required this.number});
  final String lang, number;

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          leading: const CircleAvatar(backgroundColor: Palette.paddy, child: Icon(Icons.call, color: Colors.white)),
          title: Text(tr('call_helpline', lang), style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(digits(number, lang), style: const TextStyle(fontSize: 20, letterSpacing: 1)),
          onTap: () => launchUrl(Uri(scheme: 'tel', path: number)),
        ),
      );
}

class HistoryTile extends StatelessWidget {
  const HistoryTile({super.key, required this.record});
  final Record record;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final l = s.lang;
    final r = record;
    final (color, icon) = switch (r.verdict) {
      Verdict.disease => (Palette.disease, Icons.coronavirus_outlined),
      Verdict.healthy => (Palette.healthy, Icons.check_circle_outline),
      Verdict.likely => (Palette.unsure, Icons.coronavirus_outlined),
      _ => (Palette.unsure, Icons.help_outline),
    };
    final title = switch (r.verdict) {
      Verdict.disease => s.knowledge.name(r.top.first.label, l),
      Verdict.likely => '${tr('v_likely', l)}: ${s.knowledge.name(r.top.first.label, l)}',
      _ => tr('v_${_wire(r.verdict)}', l),
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(icon, color: color, size: 30),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text('${r.crop == null ? '' : '${s.knowledge.cropName(r.crop!, l)} · '}'
            '${digits('${r.at.day}/${r.at.month}/${r.at.year}', l)}${r.offline ? ' · ${l == 'bn' ? 'অফলাইন' : 'offline'}' : ''}'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ResultPage(record: r))),
      ),
    );
  }
}

String _wire(Verdict v) => switch (v) {
      Verdict.disease => 'disease',
      Verdict.likely => 'likely',
      Verdict.healthy => 'healthy',
      Verdict.wrongCrop => 'wrong_crop',
      Verdict.notSure => 'not_sure',
    };
