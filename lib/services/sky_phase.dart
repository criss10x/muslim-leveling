import '../theme/app_theme.dart';
import 'game_service.dart';

/// Fase langit latar. 6, bukan 5: terbit sampai dzuhur bukan waktu wajib,
/// jadi diisi Dhuha. Isya berlanjut lewat tengah malam sampai subuh.
enum SkyPhase { subuh, dhuha, dzuhur, ashar, maghrib, isya }

/// [hhmm] format 'HH:mm'. Batas mulai inklusif, batas selesai eksklusif.
/// Dhuha mulai di `terbit` (langit sudah terang), bukan di `t.dhuha`;
/// jendela quest Dhuha tidak terpengaruh.
SkyPhase skyPhaseAt(Timings t, String hhmm) {
  bool within(String start, String end) =>
      !GameService.isBefore(hhmm, start) && GameService.isBefore(hhmm, end);
  if (within(t.subuh, t.terbit)) return SkyPhase.subuh;
  if (within(t.terbit, t.dzuhur)) return SkyPhase.dhuha;
  if (within(t.dzuhur, t.ashar)) return SkyPhase.dzuhur;
  if (within(t.ashar, t.maghrib)) return SkyPhase.ashar;
  if (within(t.maghrib, t.isya)) return SkyPhase.maghrib;
  return SkyPhase.isya;
}

SkyPalette skyPaletteFor(SkyPhase phase) => switch (phase) {
  SkyPhase.subuh => AppSky.subuh,
  SkyPhase.dhuha => AppSky.dhuha,
  SkyPhase.dzuhur => AppSky.dzuhur,
  SkyPhase.ashar => AppSky.ashar,
  SkyPhase.maghrib => AppSky.maghrib,
  SkyPhase.isya => AppSky.isya,
};
