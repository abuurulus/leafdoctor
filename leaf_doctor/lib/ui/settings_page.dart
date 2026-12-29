import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../main.dart';
import 'crop_picker_page.dart';
import 'theme.dart';
import 'weather_card.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  // didChangeDependencies runs again on every app-state change (this page stays alive in a
  // tab): create the controller once, or a second assignment would throw
  TextEditingController? _url;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _url ??= TextEditingController(text: AppScope.of(context).serverUrl);
  }

  @override
  void dispose() {
    _url?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final l = s.lang;
    final m = s.offlineReady ? s.offline.config.metrics : const <String, dynamic>{};
    String metric(String block) {
      final v = (m[block] as Map?)?['accuracy'];
      return v is num ? digits('${v.toStringAsFixed(1)}%', l) : tr('not_measured', l);
    }

    return Scaffold(
      appBar: AppBar(title: Text(tr('settings', l))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(tr('language', l), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: const [ButtonSegment(value: 'bn', label: Text('বাংলা')), ButtonSegment(value: 'en', label: Text('English'))],
          selected: {l},
          onSelectionChanged: (v) => s.setPrefs(lang: v.first),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.eco_outlined, color: Palette.paddy),
              title: Text(tr('my_crops', l)),
              subtitle: Text(s.myCrops.map((c) => s.knowledge.cropName(c, l)).join(', ')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CropPickerPage(initial: s.myCrops))),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.place_outlined, color: Palette.paddy),
              title: Text(tr('area', l)),
              subtitle: Text(s.place?.name ?? tr('not_set', l)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => pickPlace(context),
            ),
          ]),
        ),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: dataCredit(l)), // next to the area name above
        const SizedBox(height: 12),
        TextField(controller: _url, keyboardType: TextInputType.url,
            decoration: InputDecoration(labelText: tr('server_url', l), border: const OutlineInputBorder(),
                suffixIcon: Icon(s.online ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                    color: s.online ? Palette.paddy : Palette.disease)),
            onSubmitted: (v) => s.setPrefs(serverUrl: v)),
        const SizedBox(height: 8),
        Align(alignment: Alignment.centerRight,
            child: TextButton(onPressed: () => s.setPrefs(serverUrl: _url!.text),
                child: Text(l == 'bn' ? 'সংরক্ষণ' : 'Save'))),
        const Divider(height: 32),
        Text(tr('about', l), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(tr('about_body', l)),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('measured', l), style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text('${l == 'bn' ? 'অন্য দলের মাঠের ছবি' : "Another team's field photos"}: ${metric('external')}'),
              Text('${l == 'bn' ? 'মাঠের ছবি (পরীক্ষা অংশ)' : 'Field photos (test split)'}: ${metric('field_test')}'),
              if (s.offlineReady)
                Text('${l == 'bn' ? 'মডেল' : 'Model'}: ${s.offline.config.version}',
                    style: const TextStyle(fontSize: 13, color: Palette.soil)),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        Text(tr('privacy', l), style: const TextStyle(color: Palette.soil)),
      ]),
    );
  }
}
