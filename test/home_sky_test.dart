import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_leveling/screens/home_tab.dart';
import 'package:muslim_leveling/services/game_service.dart';
import 'package:muslim_leveling/theme/app_theme.dart';
import 'package:muslim_leveling/widgets/home_sky.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/app_wrap.dart';
import 'helpers/golden_fonts.dart';

/// Siluet masjid dan bulan di Home: kapan tampil, dan garis tanahnya selalu
/// di kaki panggung walau tinggi panggung berubah.
void main() {
  setUpAll(loadGoldenFonts);
  tearDown(() {
    GameService.setTestNow(null);
    GameService.setTestFriday(null);
    GameService.resetForTest();
    activeThemePreset = AppThemePreset.darkEmerald;
  });

  Future<void> pumpHome(
    WidgetTester tester, {
    required String now,
    List<String> logged = const [],
    AppThemePreset preset = AppThemePreset.darkEmerald,
  }) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    activeThemePreset = preset;
    GameService.setTestFriday(false);
    GameService.setTestNow(now);
    SharedPreferences.setMockInitialValues({
      'nickname': 'Kris',
      'game_state_v1': jsonEncode(
        GameState(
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
    await tester.pumpWidget(
      appWrap(
        const Scaffold(body: HomeTab()),
        theme: preset.isLight ? AppTheme.light() : AppTheme.dark(),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
  }

  MosqueSkyline skyline(WidgetTester tester) =>
      tester.widget(find.byType(MosqueSkyline));

  void expectGroundAtStage(WidgetTester tester) {
    final stage = tester.getRect(find.byKey(const Key('home-stage')));
    final top = tester.getTopLeft(find.byType(MosqueSkyline)).dy;
    expect(top + skyline(tester).ground, stage.bottom + 14);
  }

  testWidgets('maghrib: siluet berlampu dan bulan sabit', (tester) async {
    await pumpHome(tester, now: '18:10');
    expect(skyline(tester).lit, isTrue);
    expect(find.byType(CrescentMoon), findsOneWidget);
    expectGroundAtStage(tester);
  });

  testWidgets('siang: tanpa lampu dan bulan; tanah ikut tinggi panggung', (
    tester,
  ) async {
    await pumpHome(tester, now: '08:00', logged: ['subuh']);
    expect(skyline(tester).lit, isFalse);
    expect(find.byType(CrescentMoon), findsNothing);
    expect(find.byKey(const Key('home-stage-action')), findsNothing);
    expectGroundAtStage(tester);
    final before = skyline(tester).ground;

    // Tombol muncul lewat detak menit panggung, tanpa HomeTab dibangun ulang.
    GameService.setTestNow('12:30');
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(find.byKey(const Key('home-stage-action')), findsOneWidget);
    expect(skyline(tester).ground, greaterThan(before));
    expectGroundAtStage(tester);
  });

  testWidgets('tema terang tanpa siluet dan bulan', (tester) async {
    await pumpHome(
      tester,
      now: '18:10',
      preset: AppThemePreset.lightEmerald,
    );
    expect(find.byType(MosqueSkyline), findsNothing);
    expect(find.byType(CrescentMoon), findsNothing);
  });
}
