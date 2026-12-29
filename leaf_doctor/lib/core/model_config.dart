/// What the notebook writes into app_config.json next to the model (cell 28.6).
library;

class ModelConfig {
  final int inputSize;
  final double rejectBelow;
  final double minCropMass;
  final String version;
  final Map<String, dynamic> metrics;
  /// The phone file install_bundle.py copied: model_fp16.tflite, or model_fp32.tflite when fp16 failed parity.
  final String tfliteFile;

  /// A crop's own minimum confidence, where other teams' photos showed the general one is not enough (rice).
  final Map<String, double> rejectByCrop;

  /// From here up to the sure limit the app says "probably"; without the key in the file it never does.
  final double likelyFrom;
  final Map<String, double> likelyByCrop;
  const ModelConfig(this.inputSize, this.rejectBelow, this.minCropMass, this.version, this.metrics,
      [this.tfliteFile = 'model_fp16.tflite', this.rejectByCrop = const {}, this.likelyFrom = double.infinity, this.likelyByCrop = const {}]);

  factory ModelConfig.fromJson(Map<String, dynamic> j) => ModelConfig(
        ((j['input'] as Map?)?['shape'] as List?)?.elementAt(1) as int? ?? 300,
        (j['reject_below_confidence'] as num?)?.toDouble() ?? 0.70,
        (j['min_crop_mass'] as num?)?.toDouble() ?? 0.30,
        (j['model_version'] ?? j['split_id'] ?? 'unknown').toString(),
        (j['metrics'] as Map?)?.cast<String, dynamic>() ?? const {},
        (j['tflite_file'] as String?) ?? 'model_fp16.tflite',
        _limits(j['reject_below_by_crop']),
        (j['likely_from_confidence'] as num?)?.toDouble() ?? double.infinity,
        _limits(j['likely_from_by_crop']),
      );

  static Map<String, double> _limits(Object? m) =>
      {for (final e in ((m as Map?) ?? const {}).entries) e.key.toString(): (e.value as num).toDouble()};
}
