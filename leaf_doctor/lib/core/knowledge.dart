/// Farmer-facing text for each class: Bangla/English names, what it is, first steps, source.
/// assets/knowledge/diseases.json is the same file the server reads.
library;

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

class Advice {
  final String what;
  final List<String> steps;
  final String? source;
  const Advice(this.what, this.steps, this.source);
}

class Knowledge {
  Map<String, dynamic> _d = const {};
  Map<String, dynamic> _c = const {};
  Map<String, dynamic> _v = const {};
  Map<String, dynamic> helpline = const {'number': '16123'};

  Future<void> load() async {
    try {
      loadFrom(jsonDecode(await rootBundle.loadString('assets/knowledge/diseases.json')) as Map<String, dynamic>);
    } catch (_) {}
  }

  void loadFrom(Map<String, dynamic> j) {
    _d = (j['diseases'] as Map?)?.cast<String, dynamic>() ?? {};
    _c = (j['crops'] as Map?)?.cast<String, dynamic>() ?? {};
    _v = (j['verdicts'] as Map?)?.cast<String, dynamic>() ?? {};
    helpline = (j['helpline'] as Map?)?.cast<String, dynamic>() ?? helpline;
  }

  static String pretty(String label) {
    final s = (label.contains('__') ? label.split('__').last : label).replaceAll('_', ' ');
    return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
  }

  /// Exact class first, then a crop-independent entry ("*__downy_mildew") shared by several crops.
  Map? _entry(String label) => (_d[label] ?? _d['*__${label.split('__').last}']) as Map?;

  String name(String label, String lang) {
    final e = _entry(label) ?? const {};
    if (e.isEmpty && label.endsWith('__healthy')) return lang == 'bn' ? 'সুস্থ পাতা' : 'Healthy leaf'; // no advice entry
    return (e['name_$lang'] ?? e['name_en'] ?? pretty(label)).toString();
  }

  String cropName(String crop, String lang) {
    final e = (_c[crop] as Map?) ?? const {};
    return (e[lang] ?? e['en'] ?? pretty(crop)).toString();
  }

  List<String> get cropOrder => _c.keys.toList();

  /// Classes with their own advice entry for this crop, sorted by name; healthy has none.
  List<String> diseasesOf(String crop, String lang) =>
      [for (final k in _d.keys) if (k.startsWith('${crop}__')) k]..sort((a, b) => name(a, lang).compareTo(name(b, lang)));

  String? cropIcon(String crop) => ((_c[crop] as Map?)?['icon'])?.toString();
  String? cropImage(String crop) => ((_c[crop] as Map?)?['image'])?.toString();

  Advice? advice(String label, String lang) {
    final e = _entry(label);
    if (e == null) return null;
    final steps = (e['steps_$lang'] ?? e['steps_en'] ?? const []) as List;
    return Advice((e['what_$lang'] ?? e['what_en'] ?? '').toString(), [for (final s in steps) s.toString()],
        e['source']?.toString());
  }

  String verdictText(String key, String lang, {String crop = ''}) {
    final e = (_v[key] as Map?) ?? const {};
    return (e[lang] ?? e['en'] ?? '').toString().replaceAll('{crop}', crop);
  }
}
