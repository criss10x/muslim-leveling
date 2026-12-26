import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_leveling/screens/achievements_screen.dart';
import 'package:muslim_leveling/screens/asma_screen.dart';
import 'package:muslim_leveling/screens/ayat_situasi_screen.dart';
import 'package:muslim_leveling/screens/daily_highlight_screen.dart';
import 'package:muslim_leveling/screens/doa_screen.dart';
import 'package:muslim_leveling/screens/dzikir_screen.dart';
import 'package:muslim_leveling/screens/hadis_bookmarks_screen.dart';
import 'package:muslim_leveling/screens/hadis_screen.dart';
import 'package:muslim_leveling/screens/hari_penting_screen.dart';
import 'package:muslim_leveling/screens/quran_bookmarks_screen.dart';
import 'package:muslim_leveling/theme/app_icons.dart';
import 'package:muslim_leveling/widgets/common.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/app_wrap.dart';
import 'helpers/golden_fonts.dart';

/// Penjaga header layar dalam: satu komponen, tombol kembali di titik yang
/// sama, dan benar-benar menutup layar. Hadis dulu tidak punya tombol kembali.
void main() {
  setUpAll(loadGoldenFonts);

  final screens = <String, Widget>{
    'medali': const AchievementsScreen(),
    'asma': const AsmaScreen(),
    'situasi': const AyatSituasiScreen(),
    'renungan': const DailyHighlightScreen(),
    'doa': const DoaScreen(),
    'dzikir': const DzikirScreen(),
    'hadis': const HadisScreen(),
    'hadis tersimpan': const HadisBookmarksScreen(),
    'hari penting': const HariPentingScreen(),
    'bookmark quran': const QuranBookmarksScreen(),
  };

  for (final MapEntry(key: name, value: screen) in screens.entries) {
    testWidgets('$name: header bersama dan tombol kembali', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
      }

      await tester.pumpWidget(
        appWrap(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute<void>(builder: (_) => screen)),
              child: const Text('buka'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('buka'));
      await settle();

      final back = find.descendant(
        of: find.byType(ScreenHeader),
        matching: find.byIcon(AppIcons.arrowBack),
      );
      expect(back, findsOneWidget);
      expect(tester.getCenter(back).dx, 36);
      // Tidak ada latar di belakang rute yang di-push: transparan = hitam.
      final scaffold = tester.widget<Scaffold>(
        find.ancestor(of: back, matching: find.byType(Scaffold)).first,
      );
      expect(scaffold.backgroundColor, isNot(Colors.transparent));
      expect(tester.takeException(), isNull);

      await tester.tap(back);
      await settle();
      expect(find.byType(ScreenHeader), findsNothing);
      expect(find.text('buka'), findsOneWidget);
      // Habiskan timer animasi yang masih berjalan.
      await tester.pump(const Duration(seconds: 10));
    });
  }
}
