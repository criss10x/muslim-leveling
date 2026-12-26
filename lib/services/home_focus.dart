import 'game_service.dart';
import 'sky_phase.dart';

/// Keadaan satu titik sholat di panggung Home.
/// `missed` = waktunya sudah lewat tapi masih bisa dicatat (sampai 03:00).
enum PrayerDot { done, now, missed, locked }

/// Aksi utama panggung.
enum StageAction { none, logPrayer, openChest }

/// Isi panggung Home pada satu saat. Semua sholat berupa kunci ('subuh', …);
/// nama tampilannya urusan UI.
class HomeFocus {
  /// Sholat yang jadi judul.
  final String title;

  /// Sholat wajib berikutnya. Sama dengan [title] saat tidak ada waktu wajib
  /// yang sedang berjalan (terbit sampai Dzuhur, dan 03:00 sampai Subuh).
  final String next;

  /// Kelima wajib tercatat. Selalu false saat mode haid.
  final bool allDone;

  final StageAction action;

  /// Sholat yang dicatat tombol utama; null kalau [action] bukan logPrayer.
  final String? actionPrayer;

  final Map<String, PrayerDot> dots;

  const HomeFocus({
    required this.title,
    required this.next,
    required this.allDone,
    required this.action,
    required this.actionPrayer,
    required this.dots,
  });

  bool get titleDone => dots[title] == PrayerDot.done;
}

/// [hhmm] format 'HH:mm'. [logged] = kunci sholat yang tercatat hari ini.
HomeFocus homeFocusAt(
  Timings t,
  String hhmm, {
  required Set<String> logged,
  bool haid = false,
  bool chestAvailable = false,
}) {
  bool open(String p) => GameService.isPrayerWindowOpen(p, t, at: hhmm);

  final phase = skyPhaseAt(t, hhmm);
  // Fase isya berlanjut sampai Subuh, tapi hari ibadah berganti jam 03:00:
  // setelah itu Isya sudah terkunci dan belum ada sholat yang berjalan.
  final current = phase == SkyPhase.dhuha || !open(phase.name)
      ? null
      : phase.name;
  final next = GameService.wajibList.firstWhere(
    (p) => GameService.isBefore(hhmm, GameService.adzanFor(p, t)),
    orElse: () => 'subuh',
  );
  final dots = {
    for (final p in GameService.wajibList)
      p: logged.contains(p)
          ? PrayerDot.done
          : p == current
          ? PrayerDot.now
          : open(p)
          ? PrayerDot.missed
          : PrayerDot.locked,
  };
  final allDone = !haid && dots.values.every((d) => d == PrayerDot.done);

  // Sholat yang berjalan didahulukan, lalu yang terlewat paling baru.
  final toLog = dots[current] == PrayerDot.now
      ? current
      : GameService.wajibList.reversed
            .where((p) => dots[p] == PrayerDot.missed)
            .firstOrNull;
  final action = haid
      ? StageAction.none
      : allDone
      ? (chestAvailable ? StageAction.openChest : StageAction.none)
      : toLog != null
      ? StageAction.logPrayer
      : StageAction.none;

  return HomeFocus(
    title: current ?? next,
    next: next,
    allDone: allDone,
    action: action,
    actionPrayer: action == StageAction.logPrayer ? toLog : null,
    dots: dots,
  );
}
