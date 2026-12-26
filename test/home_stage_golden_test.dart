// Golden layar pertama Home di 360 x 800 dengan font asli, supaya bisa dinilai
// mata manusia: langit, panggung, kartu level, peti, akses cepat.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_leveling/screens/home_tab.dart';
import 'package:muslim_leveling/services/game_service.dart';
import 'package:muslim_leveling/theme/app_theme.dart';
import 'package:muslim_leveling/widgets/common.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/app_wrap.dart';
import 'helpers/golden_fonts.dart';

void main() {
  setUpAll(loadGoldenFonts);
  tearDown(() {
    GameService.setTestNow(null);
    GameService.setTestFriday(null);
    GameService.resetForTest();
    activeThemePreset = AppThemePreset.darkEmerald;
  });

  Future<void> shot(
    WidgetTester t,
    String name, {
    required String now,
    required List<String> logged,
    AppThemePreset preset = AppThemePreset.darkEmerald,
  }) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    activeThemePreset = preset;
    GameService.setTestFriday(false);
    GameService.setTestNow(now);
    SharedPreferences.setMockInitialValues({
      'nickname': 'Kris',
      'game_state_v1': jsonEncode(
        GameState(
          xp: 1240,
          prayerLog: [
            for (final p in logged)
              PrayerLog(
                date: GameService.todayStr(),
                prayer: p,
                time: '00:00',
                type: 'wajib',
              ),
          ],
        ).toMap(),
      ),
    });
    await t.pumpWidget(
      appWrap(
        // Kunang-kunang dan pergantian langit dimatikan: gambarnya harus tetap.
        const MediaQuery(
          data: MediaQueryData(size: Size(360, 800), disableAnimations: true),
          child: Scaffold(body: AmbientBackground(child: HomeTab())),
        ),
        theme: preset.isLight ? AppTheme.light() : AppTheme.dark(),
      ),
    );
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    await expectLater(
      find.byType(Scaffold),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  testWidgets('maghrib, belum dicatat', (t) async {
    await shot(
      t,
      'home_stage_maghrib',
      now: '18:10',
      logged: ['subuh', 'dzuhur', 'ashar'],
    );
    expect(find.text('Catat Maghrib · +25 XP'), findsOneWidget);
  });

  testWidgets('siang, ada yang terlewat', (t) async {
    await shot(t, 'home_stage_dzuhur', now: '13:00', logged: ['dzuhur']);
    expect(find.text('Catat Subuh · +30 XP'), findsOneWidget);
  });

  testWidgets('dhuha, tidak ada yang perlu dicatat', (t) async {
    await shot(t, 'home_stage_dhuha', now: '08:00', logged: ['subuh']);
    expect(find.byKey(const Key('home-stage-action')), findsNothing);
  });

  testWidgets('tema terang', (t) async {
    await shot(
      t,
      'home_stage_light',
      now: '15:40',
      logged: ['subuh'],
      preset: AppThemePreset.lightEmerald,
    );
    expect(find.text('Catat Ashar · +20 XP'), findsOneWidget);
  });
}
