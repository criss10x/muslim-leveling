import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_leveling/services/game_service.dart';
import 'package:muslim_leveling/services/sky_phase.dart';
import 'package:muslim_leveling/theme/app_theme.dart';

void main() {
  // Default Timings(): subuh 04:42, terbit 05:55, dzuhur 12:01,
  // ashar 15:20, maghrib 17:55, isya 19:08.
  final t = Timings();

  test('menit batas masuk fase baru, menit sebelumnya masih fase lama', () {
    const cases = {
      '04:41': SkyPhase.isya,
      '04:42': SkyPhase.subuh,
      '05:54': SkyPhase.subuh,
      '05:55': SkyPhase.dhuha,
      '12:00': SkyPhase.dhuha,
      '12:01': SkyPhase.dzuhur,
      '15:19': SkyPhase.dzuhur,
      '15:20': SkyPhase.ashar,
      '17:54': SkyPhase.ashar,
      '17:55': SkyPhase.maghrib,
      '19:07': SkyPhase.maghrib,
      '19:08': SkyPhase.isya,
    };
    cases.forEach(
      (hhmm, phase) => expect(skyPhaseAt(t, hhmm), phase, reason: hhmm),
    );
  });

  test('jam 7 pagi sampai sebelum dzuhur = dhuha', () {
    expect(skyPhaseAt(t, '07:00'), SkyPhase.dhuha);
    expect(skyPhaseAt(t, '10:30'), SkyPhase.dhuha);
  });

  test('isya berlanjut lewat tengah malam sampai subuh', () {
    expect(skyPhaseAt(t, '23:59'), SkyPhase.isya);
    expect(skyPhaseAt(t, '00:30'), SkyPhase.isya);
    expect(skyPhaseAt(t, '03:00'), SkyPhase.isya);
  });

  test('jadwal kota lain ikut dipakai, bukan default', () {
    final makassar = Timings(
      subuh: '04:30',
      terbit: '05:45',
      dzuhur: '11:55',
      ashar: '15:15',
      maghrib: '17:50',
      isya: '19:00',
    );
    expect(skyPhaseAt(makassar, '05:44'), SkyPhase.subuh);
    expect(skyPhaseAt(makassar, '05:45'), SkyPhase.dhuha);
    expect(skyPhaseAt(makassar, '17:50'), SkyPhase.maghrib);
  });

  test('tiap fase punya palet sendiri; siang tanpa bintang', () {
    const siang = {SkyPhase.dhuha, SkyPhase.dzuhur, SkyPhase.ashar};
    for (final p in SkyPhase.values) {
      final palette = skyPaletteFor(p);
      expect(palette.stars == 0, siang.contains(p), reason: p.name);
      // Warna terakhir gradient = kanvas.
      expect(palette.colors.length, AppSky.stops.length - 1, reason: p.name);
    }
    expect(skyPaletteFor(SkyPhase.dhuha), same(AppSky.dhuha));
    expect(skyPaletteFor(SkyPhase.maghrib), same(AppSky.maghrib));
  });
}
