import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/history.dart';
import '../core/knowledge.dart';
import '../core/l10n.dart';
import '../core/lesions.dart';
import '../core/verdict.dart';
import '../main.dart';
import 'library_page.dart';
import 'theme.dart';
import 'thread_page.dart';

class ResultPage extends StatefulWidget {
  const ResultPage({super.key, required this.record, this.serverAdvice});
  final Record record;
  final Map<String, dynamic>? serverAdvice;

  @override
  State<ResultPage> createState() => _ResultPageState();
}

class _ResultPageState extends State<ResultPage> {
  final _tts = FlutterTts();
  bool? _feedbackSent;
  Future<(double, List<Lesion>)>? _lesions; // found once, not at every rebuild

  @override
  void dispose() {
    _tts.stop();
    super.dispose();
  }

  Advice? _advice(String lang) {
    final a = widget.serverAdvice;
    if (a != null) {
      return Advice((a['what'] ?? '').toString(), [for (final s in (a['steps'] as List? ?? const [])) s.toString()],
          a['source']?.toString());
    }
    return AppScope.of(context).knowledge.advice(widget.record.top.first.label, lang);
  }

  Future<void> _speak(String text, String lang) async {
    await _tts.setLanguage(lang == 'bn' ? 'bn-BD' : 'en-US');
    await _tts.setSpeechRate(0.45);
    await _tts.speak(text);
  }

  Future<void> _feedback(bool correct) async {
    final s = AppScope.of(context);
    final r = widget.record;
    setState(() => _feedbackSent = correct);
    if (r.accessKey != null && s.online) {
      try {
        await s.api.feedback(r.id, r.accessKey!, correct: correct);
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final l = s.lang;
    final r = widget.record;
    final top = r.top.first;
    final (color, icon, key) = switch (r.verdict) {
      Verdict.disease => (Palette.disease, Icons.coronavirus_outlined, 'v_disease'),
      Verdict.likely => (Palette.unsure, Icons.coronavirus_outlined, 'v_likely'),
      Verdict.healthy => (Palette.healthy, Icons.check_circle_outline, 'v_healthy'),
      Verdict.wrongCrop => (Palette.unsure, Icons.swap_horiz, 'v_wrong_crop'),
      Verdict.notSure => (Palette.unsure, Icons.help_outline, 'v_not_sure'),
    };
    final likely = r.verdict == Verdict.likely, named = likely || r.verdict == Verdict.disease;
    // the right one is nearly always among the first two; healthy is not offered here, only in the list below
    final second = likely && r.top.length > 1 && !r.top[1].healthy ? r.top[1] : null;
    final cropName = r.crop == null ? '' : s.knowledge.cropName(r.crop!, l);
    final name = s.knowledge.name(top.label, l);
    final advice = named ? _advice(l) : null;
    final note = switch (r.verdict) {
      Verdict.likely => tr('likely_note', l),
      Verdict.healthy => tr('healthy_note', l),
      Verdict.notSure => tr('not_sure_note', l),
      Verdict.wrongCrop => tr('wrong_crop_note', l).replaceAll('{crop}', cropName),
      Verdict.disease => null,
    };
    final spoken = [
      tr(key, l),
      if (named) name,
      if (second != null) '${tr('or', l)} ${s.knowledge.name(second.label, l)}',
      ?note,
      if (advice != null) ...[advice.what, ...advice.steps],
    ].join('। ');

    return Scaffold(
      appBar: AppBar(title: Text(tr('result', l))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (r.photoPaths.isNotEmpty)
          FutureBuilder(
            future: s.history.readPhoto(r.photoPaths.first),
            builder: (context, snap) {
              if (snap.data == null) return const SizedBox.shrink();
              if (cropOf(top.label) == 'rice' && named && s.lesions.ready) _lesions ??= s.damage(snap.data!);
              return FutureBuilder(
                future: _lesions,
                builder: (context, found) => _Photo(snap.data!, found.data?.$1 ?? 1, found.data?.$2 ?? const [], color),
              );
            },
          ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: color.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(16),
              border: Border.all(color: color.withValues(alpha: 0.4))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(icon, color: color, size: 30),
              const SizedBox(width: 10),
              Expanded(child: Text(tr(key, l), style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.w700))),
            ]),
            if (named) ...[
              const SizedBox(height: 8),
              Text(name, style: Theme.of(context).textTheme.titleLarge),
              if (l == 'bn' && s.knowledge.name(top.label, 'en') != name)
                Text(s.knowledge.name(top.label, 'en'), style: const TextStyle(color: Palette.soil)),
              if (second != null) Text('${tr('or', l)} ${s.knowledge.name(second.label, l)} (${pct(second.confidence, l)})',
                  style: Theme.of(context).textTheme.titleMedium),
              if (cropName.isNotEmpty) Text(cropName, style: const TextStyle(color: Palette.soil)),
            ],
            if (note != null) ...[const SizedBox(height: 8), Text(note)],
            // a % only stands beside an answer: "not sure, 95%" confuses, and under wrong_crop every % is
            // renormalised inside the named crop (engine.py, decide()), so another crop could read "90%"
            if (named || r.verdict == Verdict.healthy) ...[
              const SizedBox(height: 12),
              Row(children: [
                Text('${tr('confidence', l)}: ${pct(top.confidence, l)}', style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(width: 12),
                Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(value: top.confidence, minHeight: 8, color: color,
                        backgroundColor: color.withValues(alpha: 0.15)))),
              ]),
            ],
            if (r.offline) ...[
              const SizedBox(height: 10),
              Row(children: [
                const Icon(Icons.phone_android, size: 18, color: Palette.soil),
                const SizedBox(width: 6),
                Expanded(child: Text(tr(r.pendingUpload ? 'offline_answer' : 'rice_answer', l), style: const TextStyle(color: Palette.soil, fontSize: 14))),
              ]),
            ],
          ]),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: () => _speak(spoken, l),
              icon: const Icon(Icons.volume_up_outlined), label: Text(tr('listen', l)))),
          const SizedBox(width: 12),
          Expanded(child: OutlinedButton.icon(
              onPressed: () => launchUrl(Uri(scheme: 'tel', path: (s.knowledge.helpline['number'] ?? '16123').toString())),
              icon: const Icon(Icons.call_outlined), label: Text(digits(s.knowledge.helpline['number'] ?? '16123', l)))),
        ]),
        if (advice != null) ...[
          const SizedBox(height: 16),
          AdviceView(advice: advice, lang: l),
        ] else if (named) ...[
          const SizedBox(height: 16),
          InfoSection(title: tr('first_steps', l), child: Text(tr('no_advice', l))),
        ],
        if (named && r.top.length > 1) ...[
          const SizedBox(height: 12),
          Card(
            child: ExpansionTile(
              initiallyExpanded: likely,
              title: Text(tr('other_possibilities', l)),
              children: [for (final c in r.top.skip(1)) _CandidateTile(c: c, lang: l)],
            ),
          ),
        ],
        // not sure / crop does not match: like a field guide, show what it might be and let
        // the farmer compare the signs - labelled as possibilities, never as the answer
        if ((r.verdict == Verdict.notSure || r.verdict == Verdict.wrongCrop) && r.crop != null) ...[
          const SizedBox(height: 16),
          InfoSection(
            title: tr('possible_problems', l),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr('possible_note', l), style: const TextStyle(color: Palette.soil)),
              const SizedBox(height: 4),
              for (final c in r.top) _CandidateTile(c: c, lang: l, showPct: false),
            ]),
          ),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: r.accessKey == null
              ? () => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('needs_online', l))))
              : () => Navigator.push(context, MaterialPageRoute(builder: (_) => ThreadPage(record: r))),
          icon: const Icon(Icons.support_agent),
          label: Text(tr('ask_expert', l)),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: _feedbackSent != null
                ? Text(tr('thanks', l), textAlign: TextAlign.center)
                : Row(children: [
                    Expanded(child: Text(tr('was_right', l))),
                    TextButton(onPressed: () => _feedback(true), child: Text(tr('yes', l))),
                    TextButton(onPressed: () => _feedback(false), child: Text(tr('no', l))),
                  ]),
          ),
        ),
      ]),
    );
  }
}

/// One possible problem; opens its page in the disease library when there is one.
class _CandidateTile extends StatelessWidget {
  const _CandidateTile({required this.c, required this.lang, this.showPct = true});
  final Candidate c;
  final String lang;
  final bool showPct;

  @override
  Widget build(BuildContext context) {
    final k = AppScope.of(context).knowledge;
    final hasPage = k.advice(c.label, lang) != null;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: Icon(c.healthy ? Icons.check_circle_outline : Icons.coronavirus_outlined,
          color: c.healthy ? Palette.healthy : Palette.disease),
      title: Text(k.name(c.label, lang)),
      subtitle: showPct ? Text(pct(c.confidence, lang)) : null,
      trailing: hasPage ? const Icon(Icons.chevron_right) : null,
      onTap: hasPage
          ? () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => DiseasePage(crop: cropOf(c.label), label: c.label)))
          : null,
    );
  }
}

/// "What it is" and the numbered first steps; shared by the result page and the disease library.
class AdviceView extends StatelessWidget {
  const AdviceView({super.key, required this.advice, required this.lang});
  final Advice advice;
  final String lang;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InfoSection(title: tr('what_is_it', lang), child: Text(advice.what)),
        const SizedBox(height: 12),
        InfoSection(
          title: tr('first_steps', lang),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (i, st) in advice.steps.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  CircleAvatar(radius: 12, backgroundColor: Palette.paddy,
                      child: Text(digits(i + 1, lang), style: const TextStyle(color: Colors.white, fontSize: 13))),
                  const SizedBox(width: 10),
                  Expanded(child: Text(st)),
                ]),
              ),
            if (advice.source?.isNotEmpty ?? false)
              Text('${tr('source', lang)}: ${advice.source}', style: const TextStyle(fontSize: 13, color: Palette.soil)),
          ]),
        ),
      ]);
}

class InfoSection extends StatelessWidget {
  const InfoSection({super.key, required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Palette.paddy)),
            const SizedBox(height: 8),
            child,
          ]),
        ),
      );
}

/// The photo with a box around every damaged spot. The page shows a 4:3 part of it, moved to where the boxes are;
/// boxes that do not fit into this part make the photo smaller, down to the whole photo.
class _Photo extends StatelessWidget {
  const _Photo(this.bytes, this.aspect, this.boxes, this.color);
  final Uint8List bytes;
  final double aspect;
  final List<Lesion> boxes;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final l = AppScope.of(context).lang;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // on a laptop the photo takes less than half of the window, so that the answer is in view
      Center(child: ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.45), child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: AspectRatio(aspectRatio: 4 / 3, child: LayoutBuilder(builder: (context, box) {
          if (boxes.isEmpty) return SizedBox.expand(child: Image.memory(bytes, fit: BoxFit.cover));
          final x0 = boxes.map((b) => b.x0).reduce(math.min), x1 = boxes.map((b) => b.x1).reduce(math.max);
          final y0 = boxes.map((b) => b.y0).reduce(math.min), y1 = boxes.map((b) => b.y1).reduce(math.max);
          final fits = 0.96 * math.min(box.maxHeight / (y1 - y0), box.maxWidth / (x1 - x0) / aspect); // height of the photo that shows every box
          final h = fits.clamp(math.min<double>(box.maxWidth / aspect, box.maxHeight), math.max<double>(box.maxWidth / aspect, box.maxHeight)), w = h * aspect;
          double shift(double mid, double size, double view) => size <= view ? (size - view) / 2 : (mid * size - view / 2).clamp(0.0, size - view);
          final dx = shift((x0 + x1) / 2, w, box.maxWidth), dy = shift((y0 + y1) / 2, h, box.maxHeight);
          return Stack(children: [
            const Positioned.fill(child: ColoredBox(color: Color(0xFFDDE5DC))), // beside a photo that had to be made smaller
            Positioned(left: -dx, top: -dy, width: w, height: h, child: Image.memory(bytes, fit: BoxFit.fill)),
            for (final b in boxes)
              Positioned(
                key: ValueKey(b),
                left: b.x0 * w - dx, top: b.y0 * h - dy, width: (b.x1 - b.x0) * w, height: (b.y1 - b.y0) * h,
                child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: Colors.white, width: 4)),
                    child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: color, width: 2.5)))),
              ),
          ]);
        })),
      ))),
      if (boxes.isNotEmpty) ...[
        const SizedBox(height: 6),
        Row(children: [
          Icon(Icons.crop_free, size: 18, color: color),
          const SizedBox(width: 6),
          Expanded(child: Text(tr('lesions_note', l).replaceAll('{n}', digits(boxes.length, l)))),
        ]),
      ],
    ]);
  }
}
