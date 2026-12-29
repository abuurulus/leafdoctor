import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../core/l10n.dart';
import '../main.dart';
import 'result_page.dart';
import 'theme.dart';

class CapturePage extends StatefulWidget {
  const CapturePage({super.key, required this.crop});
  final String? crop;

  @override
  State<CapturePage> createState() => _CapturePageState();
}

class _CapturePageState extends State<CapturePage> {
  final _picker = ImagePicker();
  final List<Uint8List> _photos = [];
  bool _busy = false;

  Future<void> _add(ImageSource src) async {
    if (_photos.length >= 3) return;
    final f = await _picker.pickImage(source: src, maxWidth: 2048, imageQuality: 92);
    if (f == null) return;
    final b = await f.readAsBytes();
    setState(() => _photos.add(b));
  }

  Future<void> _examine() async {
    final s = AppScope.of(context);
    setState(() => _busy = true);
    try {
      final o = await s.diagnose(_photos, widget.crop);
      if (!mounted) return;
      Navigator.pushReplacement(context,
          MaterialPageRoute(builder: (_) => ResultPage(record: o.record, serverAdvice: o.serverAdvice)));
    } catch (e) {
      if (!mounted) return;
      final msg = e is StateError ? tr('no_model_offline', s.lang) : '${tr('error', s.lang)}: $e';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 6)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final l = s.lang;
    final cropName = widget.crop == null ? tr('any_crop', l) : s.knowledge.cropName(widget.crop!, l);
    return Scaffold(
      appBar: AppBar(title: Text('$cropName — ${tr('check_leaf', l)}')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('tips_title', l), style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              for (final (icon, key) in [(Icons.eco_outlined, 'tip1'), (Icons.wb_sunny_outlined, 'tip2'), (Icons.center_focus_strong, 'tip3')])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Icon(icon, color: Palette.paddy),
                    const SizedBox(width: 10),
                    Expanded(child: Text(tr(key, l))),
                  ]),
                ),
            ]),
          ),
        ),
        const SizedBox(height: 16),
        Text('${tr('photos', l)} ${digits('${_photos.length}/3', l)} · ${tr('max_photos', l)}',
            style: const TextStyle(color: Palette.soil)),
        const SizedBox(height: 8),
        Row(children: [
          for (var i = 0; i < 3; i++) ...[
            Expanded(child: AspectRatio(aspectRatio: 1, child: _slot(i))),
            if (i < 2) const SizedBox(width: 8),
          ],
        ]),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: OutlinedButton.icon(
              onPressed: _busy || _photos.length >= 3 ? null : () => _add(ImageSource.camera),
              icon: const Icon(Icons.photo_camera_outlined), label: Text(tr('camera', l)))),
          const SizedBox(width: 12),
          Expanded(child: OutlinedButton.icon(
              onPressed: _busy || _photos.length >= 3 ? null : () => _add(ImageSource.gallery),
              icon: const Icon(Icons.photo_library_outlined), label: Text(tr('gallery', l)))),
        ]),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _busy || _photos.isEmpty ? null : _examine,
          icon: _busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
              : const Icon(Icons.search),
          label: Text(_busy ? tr('examining', l) : tr('examine', l)),
        ),
      ]),
    );
  }

  Widget _slot(int i) {
    if (i >= _photos.length) {
      return DecoratedBox(
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFD9CFB5), width: 1.5),
            color: const Color(0xFFF1EBDA)),
        child: const Center(child: Icon(Icons.add_a_photo_outlined, color: Palette.soil)),
      );
    }
    return Stack(fit: StackFit.expand, children: [
      ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(_photos[i], fit: BoxFit.cover)),
      Positioned(
        top: 4, right: 4,
        child: InkWell(
          onTap: _busy ? null : () => setState(() => _photos.removeAt(i)),
          child: const CircleAvatar(radius: 14, backgroundColor: Colors.black54,
              child: Icon(Icons.close, size: 16, color: Colors.white)),
        ),
      ),
    ]);
  }
}
