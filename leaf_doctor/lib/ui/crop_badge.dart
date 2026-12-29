/// A crop's picture in a round badge (home tiles, disease library). Falls back to the old
/// emoji/letter when a crop has no picture in assets/crops/.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../main.dart';
import 'theme.dart';

class CropBadge extends StatelessWidget {
  const CropBadge({super.key, required this.crop, this.radius = 20});
  final String? crop; // null = "I don't know the crop"
  final double radius;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final image = crop == null ? null : s.knowledge.cropImage(crop!);
    final Widget child;
    if (image != null) {
      child = SvgPicture.asset(image, width: radius * 1.45, height: radius * 1.45);
    } else {
      final icon = crop == null ? '?' : (s.knowledge.cropIcon(crop!) ?? crop!.characters.first);
      final isEmoji = icon.runes.first > 0x2000 && !RegExp(r'[ঀ-৿]').hasMatch(icon);
      child = Text(icon, style: TextStyle(fontSize: radius * (isEmoji ? 1.08 : 0.85), fontWeight: FontWeight.w700,
          color: crop == null ? Palette.soil : Palette.paddyDark));
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor: crop == null ? const Color(0xFFEDE6D3) : const Color(0xFFE3F0E8),
      child: child,
    );
  }
}
