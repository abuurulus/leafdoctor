/// Browse diseases by crop, offline, from the same advice file the answers use
/// (Plantix and Krishi Shomadhan both have this; farmers look things up before they photograph).
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../core/l10n.dart';
import '../main.dart';
import 'capture_page.dart';
import 'crop_badge.dart';
import 'result_page.dart';
import 'theme.dart';

class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final l = s.lang;
    final crops = [for (final c in s.crops) if (s.knowledge.diseasesOf(c, l).isNotEmpty) c];
    return Scaffold(
      appBar: AppBar(title: Text(tr('library', l))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          for (final c in crops)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ExpansionTile(
                shape: const Border(),
                leading: CropBadge(crop: c),
                title: Text(s.knowledge.cropName(c, l), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                subtitle: Text(digits('${s.knowledge.diseasesOf(c, l).length}', l) + (l == 'bn' ? 'টি সমস্যা' : ' problems')),
                children: [
                  for (final d in s.knowledge.diseasesOf(c, l))
                    ListTile(
                      title: Text(s.knowledge.name(d, l)),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(context,
                          MaterialPageRoute(builder: (_) => DiseasePage(crop: c, label: d))),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class DiseasePage extends StatefulWidget {
  const DiseasePage({super.key, required this.crop, required this.label});
  final String crop, label;

  @override
  State<DiseasePage> createState() => _DiseasePageState();
}

class _DiseasePageState extends State<DiseasePage> {
  final _tts = FlutterTts();

  @override
  void dispose() {
    _tts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final l = s.lang;
    final name = s.knowledge.name(widget.label, l);
    final advice = s.knowledge.advice(widget.label, l);
    return Scaffold(
      appBar: AppBar(title: Text(s.knowledge.cropName(widget.crop, l))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          Text(name, style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Palette.paddy)),
          if (l == 'bn' && s.knowledge.name(widget.label, 'en') != name)
            Text(s.knowledge.name(widget.label, 'en'), style: const TextStyle(color: Palette.soil)),
          const SizedBox(height: 12),
          if (advice != null) ...[
            OutlinedButton.icon(
              onPressed: () async {
                await _tts.setLanguage(l == 'bn' ? 'bn-BD' : 'en-US');
                await _tts.setSpeechRate(0.45);
                await _tts.speak([name, advice.what, ...advice.steps].join(l == 'bn' ? '। ' : '. '));
              },
              icon: const Icon(Icons.volume_up_outlined),
              label: Text(tr('listen', l)),
            ),
            const SizedBox(height: 12),
            AdviceView(advice: advice, lang: l),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CapturePage(crop: widget.crop))),
            icon: const Icon(Icons.photo_camera_outlined),
            label: Text(tr('check_this_crop', l)),
          ),
        ],
      ),
    );
  }
}
