/// "Which crops do you grow?" - shown on first start and from "Edit" on the home screen.
/// The home screen then shows only these crops, like Plantix.
library;

import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../main.dart';
import 'crop_badge.dart';
import 'theme.dart';

class CropPickerPage extends StatefulWidget {
  const CropPickerPage({super.key, this.initial = const [], this.firstRun = false});
  final List<String> initial;
  final bool firstRun;

  @override
  State<CropPickerPage> createState() => _CropPickerPageState();
}

class _CropPickerPageState extends State<CropPickerPage> {
  late final Set<String> _picked = {...widget.initial};

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final l = s.lang;
    return Scaffold(
      appBar: AppBar(title: Text(widget.firstRun ? tr('app_title', l) : tr('my_crops', l))),
      body: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1000), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (widget.firstRun) ...[
                SegmentedButton<String>(
                  segments: const [ButtonSegment(value: 'bn', label: Text('বাংলা')), ButtonSegment(value: 'en', label: Text('English'))],
                  selected: {l},
                  onSelectionChanged: (v) => s.setPrefs(lang: v.first),
                ),
                const SizedBox(height: 16),
              ],
              Text(tr('pick_crops_title', l), style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Palette.paddy)),
              Text(tr('pick_crops_sub', l), style: const TextStyle(color: Palette.soil)),
            ]),
          ),
          Expanded(
            child: GridView.extent(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              maxCrossAxisExtent: 130,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.95,
              children: [
                for (final c in s.crops)
                  _PickTile(
                    crop: c,
                    picked: _picked.contains(c),
                    onTap: () => setState(() => _picked.contains(c) ? _picked.remove(c) : _picked.add(c)),
                  ),
              ],
            ),
          ),
          SafeArea(
            minimum: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: FilledButton(
              onPressed: _picked.isEmpty
                  ? null
                  : () async {
                      await s.setMyCrops([for (final c in s.crops) if (_picked.contains(c)) c]);
                      if (context.mounted && !widget.firstRun) Navigator.pop(context);
                    },
              child: Text(_picked.isEmpty ? tr('pick_crops_btn', l) : '${tr('continue', l)} (${digits(_picked.length, l)})'),
            ),
          ),
        ],
      ))),
    );
  }
}

class _PickTile extends StatelessWidget {
  const _PickTile({required this.crop, required this.picked, required this.onTap});
  final String crop;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Material(
      color: picked ? Palette.leafTint : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16),
              border: Border.all(color: picked ? Palette.paddy : const Color(0xFFDDE5DC), width: picked ? 2 : 1)),
          padding: const EdgeInsets.all(8),
          child: Stack(children: [
            Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                CropBadge(crop: crop, radius: 26),
                const SizedBox(height: 6),
                FittedBox(fit: BoxFit.scaleDown, child: Text(s.knowledge.cropName(crop, s.lang), maxLines: 1,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
              ]),
            ),
            if (picked) const Positioned(top: 0, right: 0, child: Icon(Icons.check_circle, color: Palette.paddy, size: 22)),
          ]),
        ),
      ),
    );
  }
}
