/// The diagnosis rule. Mirrors server/app/engine.py `decide()` line for line, so an
/// offline answer and a server answer can never disagree about the same numbers.
library;

const _healthyTokens = ['healthy', 'health', 'fresh', 'normal', 'disease_free'];

bool isHealthyLabel(String label) {
  final l = label.toLowerCase();
  return _healthyTokens.any(l.contains);
}

String cropOf(String label) => label.contains('__') ? label.split('__').first : 'unknown';

enum Verdict { disease, likely, healthy, notSure, wrongCrop }

Verdict verdictFromWire(String s) => switch (s) {
      'disease' => Verdict.disease,
      'likely' => Verdict.likely,
      'healthy' => Verdict.healthy,
      'wrong_crop' => Verdict.wrongCrop,
      _ => Verdict.notSure,
    };

class Candidate {
  final String label;
  final double confidence;
  const Candidate(this.label, this.confidence);
  bool get healthy => isHealthyLabel(label);
  Map<String, dynamic> toJson() => {'label': label, 'confidence': confidence};
  factory Candidate.fromJson(Map<String, dynamic> j) =>
      Candidate(j['label'] as String, (j['confidence'] as num).toDouble());
}

class Decision {
  final Verdict verdict;
  final List<Candidate> top;
  final double? cropMass;
  const Decision(this.verdict, this.top, this.cropMass);
}

/// [probs] are the model's probabilities over [labels]. If the farmer chose a [crop],
/// probabilities are renormalised inside that crop; if the model puts less than
/// [minCropMass] on the crop at all, the photo probably is not that crop.
/// Between [likelyFrom] and the sure limit the first guess is shown as "probably", but only a disease: a sick plant
/// must never be called probably healthy. The limits of a crop or of one class (rice, mango__healthy) come first.
Decision decide(List<String> labels, List<double> probs,
    {required double rejectBelow, String? crop, double minCropMass = 0.30, int k = 3,
    Map<String, double> rejectByCrop = const {}, double likelyFrom = double.infinity, Map<String, double> likelyByCrop = const {}}) {
  var p = List<double>.from(probs);
  var idx = List<int>.generate(labels.length, (i) => i);
  double? cropMass;
  if (crop != null) {
    final keep = [for (final l in labels) cropOf(l) == crop];
    if (keep.contains(true)) {
      cropMass = 0;
      for (var i = 0; i < p.length; i++) {
        if (keep[i]) cropMass = cropMass! + p[i];
      }
      idx = [for (var i = 0; i < labels.length; i++) if (keep[i]) i];
      final s = cropMass!;
      p = [for (var i = 0; i < p.length; i++) keep[i] && s > 0 ? p[i] / s : 0.0];
    }
  }
  idx.sort((a, b) => p[b].compareTo(p[a]));
  final top = [for (final i in idx.take(k)) Candidate(labels[i], p[i])];
  final best = top.first, of = cropOf(best.label);
  final Verdict v;
  if (cropMass != null && cropMass < minCropMass) {
    v = Verdict.wrongCrop;
  } else if (best.confidence < (rejectByCrop[best.label] ?? rejectByCrop[of] ?? rejectBelow)) {
    v = !best.healthy && best.confidence >= (likelyByCrop[of] ?? likelyFrom) ? Verdict.likely : Verdict.notSure;
  } else if (best.healthy) {
    v = Verdict.healthy;
  } else {
    v = Verdict.disease;
  }
  return Decision(v, top, cropMass);
}

/// Several photos of one plant: average their probabilities before deciding.
List<double> averageProbs(List<List<double>> all) {
  final out = List<double>.filled(all.first.length, 0);
  for (final p in all) {
    for (var i = 0; i < out.length; i++) {
      out[i] += p[i] / all.length;
    }
  }
  return out;
}
