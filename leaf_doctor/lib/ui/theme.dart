/// Look and feel: a clean field-app layout (white cards on a pale leaf-grey ground, bottom
/// tabs, like Plantix) in our own colours - paddy green, jute gold - with the nakshi-kantha
/// running stitch kept as the one ornament. Colours were checked for >= 4.5:1 text contrast.
library;

import 'package:material_ui/material_ui.dart';

class Palette {
  static const paddy = Color(0xFF0B6E4F); // primary: text 6.25:1 on white, 5.74:1 on cream, 5.33:1 on leafTint
  static const paddyDark = Color(0xFF064A35);
  static const leafTint = Color(0xFFE3F0E8); // selected crop, soft fills
  static const jute = Color(0xFFB7862B); // accents and stitches, not body text
  static const cream = Color(0xFFF3F6F2); // page background: pale leaf grey
  static const soil = Color(0xFF5A4636); // secondary text 8.88:1 on white
  static const sky = Color(0xFF1F6FB2); // weather; 5.28:1 on white
  static const disease = Color(0xFFB3261E); // red of the flag, for "disease found"
  static const healthy = Color(0xFF2E7D32);
  static const unsure = Color(0xFF8A6100); // amber that still passes 4.5:1 on white
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: Palette.paddy, primary: Palette.paddy,
      secondary: Palette.jute, surface: Colors.white, error: Palette.disease);
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: 'HindSiliguri');
  return base.copyWith(
    scaffoldBackgroundColor: Palette.cream,
    appBarTheme: const AppBarTheme(backgroundColor: Palette.paddy, foregroundColor: Colors.white, centerTitle: false),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: Palette.leafTint,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith((st) => TextStyle(fontFamily: 'HindSiliguri', fontSize: 13,
          fontWeight: st.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          color: st.contains(WidgetState.selected) ? Palette.paddy : Palette.soil)),
    ),
    // Bangla conjuncts need line height; farmers need size
    // copyWith replaces whole styles, so the font family is applied AFTER it - otherwise
    // these four styles silently fall back to Roboto (and Android's own Bangla font)
    textTheme: base.textTheme.copyWith(
      bodyLarge: const TextStyle(fontSize: 18, height: 1.5),
      bodyMedium: const TextStyle(fontSize: 16, height: 1.5),
      titleLarge: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, height: 1.35),
      titleMedium: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, height: 1.4),
    ).apply(fontFamily: 'HindSiliguri', bodyColor: const Color(0xFF1F1A14), displayColor: const Color(0xFF1F1A14)),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56),
          textStyle: const TextStyle(fontFamily: 'HindSiliguri', fontSize: 18, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52),
          textStyle: const TextStyle(fontFamily: 'HindSiliguri', fontSize: 17, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
    ),
    cardTheme: CardThemeData(color: Colors.white, elevation: 1, shadowColor: const Color(0x33000000), margin: EdgeInsets.zero,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
  );
}

/// A kantha running stitch drawn inside a rounded rectangle.
class KanthaBorder extends StatelessWidget {
  const KanthaBorder({super.key, required this.child, this.color = Palette.jute});
  final Widget child;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(foregroundPainter: _Stitch(color), child: child);
}

class _Stitch extends CustomPainter {
  _Stitch(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final r = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(16)).deflate(7);
    for (final m in (Path()..addRRect(r)).computeMetrics()) {
      for (double d = 0; d < m.length; d += 12) {
        final a = m.getTangentForOffset(d)!.position;
        final b = m.getTangentForOffset((d + 6).clamp(0, m.length))!.position;
        canvas.drawLine(a, b, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _Stitch old) => old.color != color;
}
