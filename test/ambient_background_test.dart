import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_leveling/services/game_service.dart';
import 'package:muslim_leveling/services/sky_phase.dart';
import 'package:muslim_leveling/theme/app_theme.dart';
import 'package:muslim_leveling/widgets/common.dart';
import 'helpers/app_wrap.dart';

Finder _sky(SkyPhase p) => find.byKey(ValueKey<SkyPhase>(p));

void main() {
  setUp(() {
    activeThemePreset = AppThemePreset.darkEmerald;
    GameService.resetForTest(); // Timings() default
  });
  tearDown(() {
    GameService.clearTestNow();
    activeThemePreset = AppThemePreset.darkEmerald;
  });

  Future<void> pumpBg(WidgetTester tester, {bool reduceMotion = false}) async {
    await tester.pumpWidget(
      appWrap(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: reduceMotion,
            ),
            child: const AmbientBackground(child: SizedBox.expand()),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('18:00 merender langit maghrib', (tester) async {
    GameService.setTestNow('18:00');
    await pumpBg(tester);
    expect(_sky(SkyPhase.maghrib), findsOneWidget);
    expect(_sky(SkyPhase.isya), findsNothing);
  });

  testWidgets('07:00 merender langit dhuha', (tester) async {
    GameService.setTestNow('07:00');
    await pumpBg(tester);
    expect(_sky(SkyPhase.dhuha), findsOneWidget);
  });

  testWidgets('stateVersion berubah: crossfade lalu fase baru', (tester) async {
    GameService.setTestNow('17:54');
    await pumpBg(tester);
    expect(_sky(SkyPhase.ashar), findsOneWidget);

    GameService.setTestNow('17:55');
    GameService.stateVersion.value++;
    await tester.pump();
    // Di tengah crossfade dua lapisan hidup bersamaan.
    expect(_sky(SkyPhase.ashar), findsOneWidget);
    expect(_sky(SkyPhase.maghrib), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1300));
    expect(_sky(SkyPhase.ashar), findsNothing);
    expect(_sky(SkyPhase.maghrib), findsOneWidget);
  });

  testWidgets('timer per menit mengganti fase tanpa event lain', (
    tester,
  ) async {
    GameService.setTestNow('12:00');
    await pumpBg(tester);
    expect(_sky(SkyPhase.dhuha), findsOneWidget);

    GameService.setTestNow('12:01');
    await tester.pump(const Duration(minutes: 1));
    await tester.pump(const Duration(milliseconds: 1300));
    expect(_sky(SkyPhase.dzuhur), findsOneWidget);
    expect(_sky(SkyPhase.dhuha), findsNothing);
  });

  testWidgets('kurangi animasi: fase ganti tanpa crossfade', (tester) async {
    GameService.setTestNow('17:54');
    await pumpBg(tester, reduceMotion: true);

    GameService.setTestNow('17:55');
    GameService.stateVersion.value++;
    await tester.pump();
    expect(_sky(SkyPhase.ashar), findsNothing);
    expect(_sky(SkyPhase.maghrib), findsOneWidget);
  });

  testWidgets('isya berbintang, maghrib tidak', (tester) async {
    GameService.setTestNow('20:00');
    await pumpBg(tester);
    expect(
      find.descendant(of: _sky(SkyPhase.isya), matching: find.byType(CustomPaint)),
      findsOneWidget,
    );

    GameService.setTestNow('18:00');
    GameService.stateVersion.value++;
    await tester.pump(const Duration(milliseconds: 1300));
    expect(
      find.descendant(
        of: _sky(SkyPhase.maghrib),
        matching: find.byType(CustomPaint),
      ),
      findsNothing,
    );
  });

  testWidgets('tema terang tidak merender langit', (tester) async {
    activeThemePreset = AppThemePreset.lightEmerald;
    GameService.setTestNow('18:00');
    await pumpBg(tester);
    for (final p in SkyPhase.values) {
      expect(_sky(p), findsNothing, reason: p.name);
    }
  });

  testWidgets('dispose melepas timer dan listener', (tester) async {
    GameService.setTestNow('18:00');
    await pumpBg(tester);
    await tester.pumpWidget(const SizedBox());

    GameService.stateVersion.value++;
    await tester.pump(const Duration(minutes: 2));
    expect(tester.takeException(), isNull);
  });
}
