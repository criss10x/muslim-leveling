import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Siluet masjid di kaki panggung Home, khusus tema gelap. Warnanya warna
/// kanvas, jadi tanahnya menyatu dengan layar di bawah langit.
class MosqueSkyline extends StatelessWidget {
  /// Jarak garis tanah dari tepi atas widget.
  final double ground;

  /// Jendela menyala: Subuh, Maghrib, Isya.
  final bool lit;

  const MosqueSkyline({super.key, required this.ground, required this.lit});

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _SkylinePainter(
      ground: ground,
      lit: lit,
      ink: AppColors.background,
    ),
  );
}

class _SkylinePainter extends CustomPainter {
  final double ground;
  final bool lit;
  final Color ink;
  const _SkylinePainter({
    required this.ground,
    required this.lit,
    required this.ink,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // Digambar untuk lebar 360dp; di tablet berhenti membesar.
    final s = math.min(size.width / 360, 1.4);
    canvas.drawPath(
      _city(size.width, s),
      Paint()..color = ink.withValues(alpha: 0.4),
    );
    // Titik sholat ke-4 dari 5 ada tepat di depan kubah utama.
    final center = 16 + (size.width - 32) * 0.7;
    canvas.drawPath(_mosque(center, s, size), Paint()..color = ink);
    if (lit) {
      final lamp = Paint()..color = AppSky.lamp;
      for (var i = -3; i <= 3; i++) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(center + i * 14 * s, ground - 11 * s),
              width: 3 * s,
              height: 8 * s,
            ),
            Radius.circular(1.5 * s),
          ),
          lamp,
        );
      }
    }
  }

  /// Kota di kejauhan. Seed tetap supaya bentuknya sama di tiap paint.
  Path _city(double width, double s) {
    final path = Path();
    final rng = math.Random(3);
    for (var x = -6.0; x < width;) {
      final w = (12 + rng.nextDouble() * 18) * s;
      final h = (12 + rng.nextDouble() * 14) * s;
      path.addRect(Rect.fromLTWH(x, ground - h, w + 0.5, h));
      if (rng.nextDouble() < 0.35) {
        _dome(path, x + w / 2, ground - h, w * 0.8, w * 0.45);
      }
      x += w;
    }
    _minaret(path, 82 * s, 5 * s, 64 * s);
    return path;
  }

  Path _mosque(double cx, double s, Size size) {
    final path = Path()
      ..moveTo(0, ground)
      ..quadraticBezierTo(
        size.width * 0.2,
        ground - 8 * s,
        size.width * 0.42,
        ground,
      )
      ..lineTo(size.width, ground)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    void block(double halfWidth, double top) => path.addRect(
      Rect.fromLTRB(
        cx - halfWidth * s,
        ground - top * s,
        cx + halfWidth * s,
        ground + 1,
      ),
    );
    block(98, 12);
    block(54, 25);
    block(27, 34);
    _dome(path, cx, ground - 34 * s, 52 * s, 28 * s);
    _dome(path, cx - 40 * s, ground - 25 * s, 24 * s, 14 * s);
    _dome(path, cx + 40 * s, ground - 25 * s, 24 * s, 14 * s);
    // Jangan ditinggikan: tanpa tombol "Catat", tepat di atasnya ada teks
    // hitung mundur panggung.
    _minaret(path, cx - 98 * s, 6 * s, 86 * s);
    _minaret(path, cx + 98 * s, 6 * s, 86 * s);
    return path;
  }

  // Semua bentuk diputar searah jarum jam: fill nonZero menyatukan yang
  // bertumpuk, bukan melubanginya.
  void _dome(Path path, double cx, double base, double w, double h) {
    path
      ..moveTo(cx - w * 0.46, base)
      ..cubicTo(
        cx - w * 0.64,
        base - h * 0.62,
        cx - w * 0.2,
        base - h * 0.9,
        cx,
        base - h * 1.2,
      )
      ..cubicTo(
        cx + w * 0.2,
        base - h * 0.9,
        cx + w * 0.64,
        base - h * 0.62,
        cx + w * 0.46,
        base,
      )
      ..close()
      ..addRect(Rect.fromLTRB(cx - 0.5, base - h * 1.45, cx + 0.5, base));
  }

  void _minaret(Path path, double x, double w, double h) {
    void part(double from, double to, double width) => path.addRect(
      Rect.fromLTRB(
        x - w * width / 2,
        ground - h * to,
        x + w * width / 2,
        ground - h * from,
      ),
    );
    part(0, 0.62, 1);
    part(0.60, 0.635, 1.7);
    part(0.62, 0.82, 0.74);
    part(0.80, 0.83, 1.3);
    path
      ..moveTo(x - w * 0.42, ground - h * 0.82)
      ..lineTo(x, ground - h)
      ..lineTo(x + w * 0.42, ground - h * 0.82)
      ..close()
      ..addRect(
        Rect.fromLTRB(x - 0.5, ground - h * 1.06, x + 0.5, ground - h * 0.96),
      );
  }

  @override
  bool shouldRepaint(_SkylinePainter old) =>
      old.ground != ground || old.lit != lit || old.ink != ink;
}

/// Bulan sabit di kanan judul Home saat Maghrib dan Isya. Ikut bergulir
/// bersama panggung, jadi tidak pernah lewat di belakang teks lain.
class CrescentMoon extends StatelessWidget {
  const CrescentMoon({super.key});

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: 32,
    child: CustomPaint(painter: _MoonPainter()),
  );
}

class _MoonPainter extends CustomPainter {
  const _MoonPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final halo = Rect.fromCircle(center: c, radius: r * 3);
    canvas.drawCircle(
      c,
      r * 3,
      Paint()
        ..shader = RadialGradient(
          colors: [
            AppSky.moon.withValues(alpha: 0.14),
            AppSky.moon.withValues(alpha: 0),
          ],
        ).createShader(halo),
    );
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addOval(Rect.fromCircle(center: c, radius: r)),
        Path()..addOval(
          Rect.fromCircle(center: c + Offset(r * 0.52, -r * 0.2), radius: r),
        ),
      ),
      Paint()..color = AppSky.moon,
    );
  }

  @override
  bool shouldRepaint(_MoonPainter old) => false;
}
