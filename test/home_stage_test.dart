import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_leveling/l10n/app_localizations.dart';
import 'package:muslim_leveling/screens/dashboard_shell.dart';
import 'package:muslim_leveling/screens/home_tab.dart';
import 'package:muslim_leveling/services/game_service.dart';
import 'package:muslim_leveling/services/locale_service.dart';
import 'package:muslim_leveling/theme/app_theme.dart';
import 'package:muslim_leveling/widgets/home_stage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/app_wrap.dart';
import 'helpers/golden_fonts.dart';

/// Panggung sholat di puncak Home. Isi tiap keadaan diuji di
/// home_focus_test; di sini: yang tergambar, yang bisa diketuk, dan muat di
/// layar.
void main() {
  // Font asli: font bawaan flutter_test jauh lebih lebar, jadi ukuran layar
  // yang diuji di sini tidak akan berarti apa-apa.
  setUpAll(loadGoldenFonts);

  final timings = Timings(
    imsak: '04:10',
    subuh: '04:20',
    terbit: '05:35',
    dhuha: '06:00',
    dzuhur: '12:00',
    ashar: '15:20',
    maghrib: '18:00',
    isya: '19:10',
  );

  setUp(() {
    activeThemePreset = AppThemePreset.darkEmerald;
    SharedPreferences.setMockInitialValues({});
    GameService.setTestFriday(false);
  });
  tearDown(() {
    GameService.setTestNow(null);
    GameService.setTestFriday(null);
    GameService.resetForTest();
  });

  GameState stateWith(Iterable<String> logged, {bool haid = false}) =>
      GameState(
        timings: timings,
        haidMode: haid,
        prayerLog: [
          for (final p in logged)
            PrayerLog(
              date: GameService.todayStr(),
              prayer: p,
              time: '00:00',
              type: 'wajib',
            ),
        ],
      );

  Future<List<String>> pumpStage(
    WidgetTester t,
    String now, {
    Iterable<String> logged = const [],
    bool haid = false,
    Size size = const Size(360, 800),
    double scale = 1,
    Locale locale = const Locale('id'),
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    GameService.setTestNow(now);
    final state = stateWith(logged, haid: haid);
    GameService.setStateForTest(state);
    final taps = <String>[];
    await t.pumpWidget(
      appWrap(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                child: HomeStage(
                  state: state,
                  nickname: 'Abdurrahman Fatah Wijaya',
                  onPrayerTap: taps.add,
                  onOpenChest: () => taps.add('chest'),
                ),
              ),
            ),
          ),
        ),
        locale: locale,
        theme: AppTheme.dark(),
      ),
    );
    await t.pump();
    return taps;
  }

  final action = find.byKey(const Key('home-stage-action'));
  Finder dot(String p) => find.byKey(Key('home-dot-$p'));

  testWidgets('tombol mencatat sholat yang berjalan dengan XP asli', (t) async {
    final taps = await pumpStage(t, '15:40', logged: ['subuh', 'dzuhur']);
    expect(find.text('Catat Ashar · +20 XP'), findsOneWidget);
    expect(find.text('Maghrib · 2j 20m lagi'), findsOneWidget);
    await t.tap(action);
    expect(taps, ['ashar']);
  });

  testWidgets('setiap titik meneruskan ketukan dan minimal 48 x 48', (t) async {
    final taps = await pumpStage(t, '15:40', size: const Size(320, 640));
    for (final p in GameService.wajibList) {
      final size = t.getSize(dot(p));
      expect(size.width, greaterThanOrEqualTo(48), reason: p);
      expect(size.height, greaterThanOrEqualTo(48), reason: p);
      await t.tap(dot(p));
    }
    expect(taps, GameService.wajibList);
  });

  testWidgets('titik dibacakan lengkap: nama, jam, keadaan', (t) async {
    final handle = t.ensureSemantics();
    await pumpStage(t, '15:40', logged: ['subuh']);
    expect(find.bySemanticsLabel('Subuh, 04:20, sudah dicatat'), findsOneWidget);
    expect(find.bySemanticsLabel('Dzuhur, 12:00, belum dicatat'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Ashar, 15:20, waktunya sekarang, belum dicatat'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('Isya, 19:10, belum masuk waktu'),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('hitung mundur bergerak tiap menit', (t) async {
    await pumpStage(t, '15:40');
    GameService.setTestNow('15:41');
    await t.pump(const Duration(minutes: 1));
    expect(find.text('Maghrib · 2j 19m lagi'), findsOneWidget);
  });

  testWidgets('pagi: judul sholat berikutnya, baris waktu menyebut jamnya', (
    t,
  ) async {
    await pumpStage(t, '09:00', logged: ['subuh']);
    expect(find.text('12:00 · 3j 0m lagi'), findsOneWidget);
    expect(action, findsNothing);
  });

  testWidgets('Jumat: Dzuhur tampil sebagai Jumat', (t) async {
    GameService.setTestFriday(true);
    await pumpStage(t, '12:30', logged: ['subuh']);
    expect(find.text('Catat Jumat · +20 XP'), findsOneWidget);
    expect(find.text('Dzuhur'), findsNothing);
  });

  testWidgets('5 dari 5 menawarkan peti', (t) async {
    final taps = await pumpStage(t, '20:00', logged: GameService.wajibList);
    expect(find.text('5 dari 5 selesai'), findsOneWidget);
    await t.tap(action);
    expect(taps, ['chest']);
  });

  testWidgets('mode haid: tanpa tombol, titik tetap bisa diketuk', (t) async {
    final taps = await pumpStage(t, '15:40', haid: true);
    expect(action, findsNothing);
    expect(find.text('mode haid · streak di-freeze'), findsOneWidget);
    await t.tap(dot('ashar'));
    expect(taps, ['ashar']);
  });

  for (final locale in LocaleNotifier.supported) {
    testWidgets('muat di 320, 360, 412 dp, skala 1 dan 2 — $locale', (t) async {
      for (final width in [320.0, 360.0, 412.0]) {
        for (final scale in [1.0, 2.0]) {
          for (final haid in [false, true]) {
            await pumpStage(
              t,
              '15:40',
              logged: ['ashar'],
              haid: haid,
              size: Size(width, 800),
              scale: scale,
              locale: locale,
            );
            expect(
              t.takeException(),
              isNull,
              reason: '$locale ${width}dp x$scale haid=$haid',
            );
          }
        }
      }
    });
  }

  for (final locale in LocaleNotifier.supported) {
    testWidgets('seluruh Home dan nav muat di 320 dp — $locale', (t) async {
      // Tinggi 2400 supaya semua bagian Home ikut dibangun.
      t.view.physicalSize = const Size(320, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      GameService.setTestNow('15:40');
      await t.pumpWidget(
        appWrap(const DashboardShell(), locale: locale, theme: AppTheme.dark()),
      );
      await t.pump(const Duration(milliseconds: 300));
      expect(t.takeException(), isNull);

      final label = lookupAppL10n(locale).tabQuran.toUpperCase();
      expect(t.getSize(find.text(label)).height, lessThan(20));
    });
  }

  testWidgets('layar pertama 360 x 800 memuat seluruh panggung', (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    GameService.setTestNow('15:40');
    await t.pumpWidget(
      appWrap(const Scaffold(body: HomeTab()), theme: AppTheme.dark()),
    );
    await t.pump(const Duration(milliseconds: 300));

    // 64 = tinggi nav bar, 48 = status bar + inset bawah.
    const visible = 800.0 - 64 - 48;
    expect(t.getRect(action).bottom, lessThan(visible));
    for (final p in GameService.wajibList) {
      expect(t.getRect(dot(p)).bottom, lessThan(visible), reason: p);
    }
  });

  group('menghapus catatan sholat', () {
    Future<AppL10n> pumpHomeLogged(WidgetTester t) async {
      GameService.setTestNow('15:40');
      await GameService.load();
      await GameService.logPrayerAsync('subuh', 'wajib');
      await t.pumpWidget(
        appWrap(const Scaffold(body: HomeTab()), theme: AppTheme.dark()),
      );
      await t.pump(const Duration(milliseconds: 300));
      expect(GameService.isPrayerCheckedToday('subuh'), isTrue);
      await t.tap(dot('subuh'));
      await t.pump(const Duration(milliseconds: 300));
      final l10n = AppL10n.of(t.element(find.byType(HomeTab)));
      expect(find.text(l10n.homeUnlogTitle('Subuh')), findsOneWidget);
      return l10n;
    }

    testWidgets('batal: catatan tetap ada', (t) async {
      final l10n = await pumpHomeLogged(t);
      await t.tap(find.text(l10n.commonCancel));
      await t.pump(const Duration(milliseconds: 300));
      expect(GameService.isPrayerCheckedToday('subuh'), isTrue);
    });

    testWidgets('hapus: catatan hilang', (t) async {
      final l10n = await pumpHomeLogged(t);
      await t.tap(find.text(l10n.homeUnlogConfirm));
      await t.pump(const Duration(milliseconds: 300));
      expect(GameService.isPrayerCheckedToday('subuh'), isFalse);
      // Toast setelah menghapus memakai timer; habiskan dulu.
      await t.pump(const Duration(seconds: 6));
    });
  });
}
