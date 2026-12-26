import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_leveling/services/game_service.dart';
import 'package:muslim_leveling/services/home_focus.dart';

/// Keadaan panggung Home — tiap baris tabel di
/// docs/superpowers/specs/2026-12-26-home-sekarang-dulu-design.md.
void main() {
  final t = Timings(
    imsak: '04:10',
    subuh: '04:20',
    terbit: '05:35',
    dhuha: '06:00',
    dzuhur: '12:00',
    ashar: '15:20',
    maghrib: '18:00',
    isya: '19:10',
  );
  const all = {'subuh', 'dzuhur', 'ashar', 'maghrib', 'isya'};

  HomeFocus at(
    String hhmm, {
    Set<String> logged = const {},
    bool haid = false,
    bool chest = false,
  }) => homeFocusAt(t, hhmm, logged: logged, haid: haid, chestAvailable: chest);

  test('waktu berjalan, belum dicatat: ajak catat sholat itu', () {
    final f = at('15:40', logged: {'subuh', 'dzuhur'});
    expect(f.title, 'ashar');
    expect(f.next, 'maghrib');
    expect(f.titleDone, isFalse);
    expect(f.action, StageAction.logPrayer);
    expect(f.actionPrayer, 'ashar');
    expect(f.dots, {
      'subuh': PrayerDot.done,
      'dzuhur': PrayerDot.done,
      'ashar': PrayerDot.now,
      'maghrib': PrayerDot.locked,
      'isya': PrayerDot.locked,
    });
  });

  test('sholat berjalan didahulukan dari yang terlewat', () {
    final f = at('15:40');
    expect(f.actionPrayer, 'ashar');
    expect(f.dots['subuh'], PrayerDot.missed);
    expect(f.dots['dzuhur'], PrayerDot.missed);
  });

  test('sudah dicatat: tawarkan yang terlewat paling baru', () {
    final f = at('15:40', logged: {'ashar'});
    expect(f.title, 'ashar');
    expect(f.titleDone, isTrue);
    expect(f.actionPrayer, 'dzuhur');
  });

  test('sudah dicatat dan tidak ada yang terlewat: tanpa tombol', () {
    final f = at('15:40', logged: {'subuh', 'dzuhur', 'ashar'});
    expect(f.action, StageAction.none);
    expect(f.actionPrayer, isNull);
  });

  test('terbit sampai Dzuhur: judul sholat berikutnya, Subuh masih terbuka', () {
    final f = at('09:00');
    expect(f.title, 'dzuhur');
    expect(f.next, 'dzuhur');
    expect(f.dots['subuh'], PrayerDot.missed);
    expect(f.actionPrayer, 'subuh');
    expect(at('09:00', logged: {'subuh'}).action, StageAction.none);
  });

  test('batas adzan dan terbit inklusif di awal', () {
    expect(at('04:19').title, 'subuh');
    expect(at('04:19').action, StageAction.none);
    expect(at('04:20').actionPrayer, 'subuh');
    expect(at('05:34').dots['subuh'], PrayerDot.now);
    expect(at('05:35').dots['subuh'], PrayerDot.missed);
    expect(at('11:59').dots['dzuhur'], PrayerDot.locked);
    expect(at('12:00').dots['dzuhur'], PrayerDot.now);
  });

  test('Isya berjalan lewat tengah malam sampai 03:00', () {
    for (final jam in ['19:10', '23:59', '00:00', '02:59']) {
      final f = at(jam);
      expect(f.title, 'isya', reason: jam);
      expect(f.next, 'subuh', reason: jam);
      expect(f.dots['isya'], PrayerDot.now, reason: jam);
      expect(f.dots['maghrib'], PrayerDot.missed, reason: jam);
    }
  });

  test('03:00 sampai Subuh: hari baru, semua terkunci', () {
    final f = at('03:00');
    expect(f.title, 'subuh');
    expect(f.next, 'subuh');
    expect(f.action, StageAction.none);
    expect(f.dots.values, everyElement(PrayerDot.locked));
  });

  test('5 dari 5: buka peti kalau masih ada', () {
    expect(at('20:00', logged: all).allDone, isTrue);
    expect(at('20:00', logged: all).action, StageAction.none);
    expect(at('20:00', logged: all, chest: true).action, StageAction.openChest);
  });

  test('peti yang sudah siap di 3 sholat tidak menggeser ajakan mencatat', () {
    final f = at('15:40', logged: {'subuh', 'dzuhur', 'isya'}, chest: true);
    expect(f.actionPrayer, 'ashar');
  });

  test('mode haid mengalahkan semua ajakan', () {
    final f = at('15:40', haid: true);
    expect(f.title, 'ashar');
    expect(f.action, StageAction.none);
    expect(f.dots['ashar'], PrayerDot.now);

    final full = at('20:00', logged: all, haid: true, chest: true);
    expect(full.allDone, isFalse);
    expect(full.action, StageAction.none);
  });

  test('XP di label sama dengan XP yang benar-benar diberikan', () {
    addTearDown(() {
      GameService.setTestNow(null);
      GameService.resetForTest();
    });
    GameService.setTestNow('23:00');
    for (final p in GameService.wajibList) {
      final res = GameService.logPrayer(GameState(timings: t), p, 'wajib');
      expect(res!.$2, GameService.wajibXp[p], reason: p);
    }
  });
}
