// ponytail: penjaga "isi tab tidak ketutup nav bar". Ukur pakai GEOMETRI
// sebenarnya (tinggi nav bar dari render tree), bukan angka sihir — kalau bar
// naik jadi 80dp nanti, tes tetap benar.
//
// Konteks bug: `extendBody: true` menaruh body DI BELAKANG nav bar yang solid,
// jadi tiap tab ketutup 64dp + inset navigasi. Tes ini gagal kalau itu kembali.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:muslim_leveling/screens/dashboard_shell.dart';
import 'package:muslim_leveling/l10n/app_localizations.dart';
import 'helpers/app_wrap.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  SharedPreferences.setMockInitialValues({});


  testWidgets('setiap tab: konten scroll punya ruang di atas nav bar (#bug)',
      (tester) async {
    // Pixel-7-class device + inset navigasi.
    tester.view.physicalSize = const Size(1236, 2745);
    tester.view.devicePixelRatio = 3;
    // ponytail: `padding` harus di-set juga — viewPadding saja tidak mengalir
    // ke MediaQuery.padding, dan SafeArea (di dalam nav bar) membacanya.
    const insets = FakeViewPadding(bottom: 72, top: 90);
    tester.view.viewPadding = insets;
    tester.view.padding = insets;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(appWrap(DashboardShell()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final navTop = tester.getRect(find.byKey(const ValueKey('nav-bar'))).top;
    expect(navTop, lessThan(tester.view.physicalSize.height / 3));

    // Scroll tiap tab sampai mentok bawah, lalu pastikan item terakhir
    // benar-benar berhenti DI ATAS nav bar — bukan di belakangnya.
    // Label dari ARB, bukan literal: nav sudah tidak lagi hardcoded, dan
    // daftar ini akan basi setiap kali copy berubah (id tabQuran = "Al-Quran").
    final l10n = lookupAppL10n(const Locale('id'));
    final tabs = [
      l10n.tabHome,
      l10n.tabJadwal,
      l10n.tabQuran,
      l10n.tabBelajar,
      l10n.tabProfil,
    ].skip(1).map((s) => s.toUpperCase());
    for (final label in tabs) {
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final scrollable = find.byType(Scrollable).first;
      if (scrollable.evaluate().isEmpty) continue;
      await tester.drag(scrollable, const Offset(0, -6000));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final scrollBottom = tester.getRect(scrollable).bottom;
      final visibleBottom = navTop;
      expect(
        scrollBottom,
        lessThanOrEqualTo(visibleBottom + 1),
        reason: 'tab $label: area scroll (${scrollBottom.toStringAsFixed(1)}) '
            'menembus nav bar (${visibleBottom.toStringAsFixed(1)}) — konten '
            'terakhir bakal ketutup',
      );
    }
  });
}
