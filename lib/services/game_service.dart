import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:collection/collection.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'cloud_sync.dart';
import 'backup_merge.dart';
import 'cosmetic_catalog.dart';
import 'cosmetic_service.dart';
import 'quran_data.dart';
import 'achievement_service.dart';
import 'meta_app_events_service.dart';
import 'widget_snapshot.dart';
import 'locale_service.dart';
import 'prayer_service.dart';
import '../l10n/app_localizations.dart';
import '../l10n/quest_texts.g.dart';

// ponytail: single-file game state. No riverpod, no bloc.
// Port dari V3 GameViewModel logic. State persisted as JSON di SharedPreferences.

// ─── Data models (mirror V3 DataModels.kt) ───

class Timings {
  final String imsak, subuh, terbit, dhuha, dzuhur, ashar, maghrib, isya;
  Timings({
    this.imsak = '04:30',
    this.subuh = '04:42',
    this.terbit = '05:55',
    this.dhuha = '06:20',
    this.dzuhur = '12:01',
    this.ashar = '15:20',
    this.maghrib = '17:55',
    this.isya = '19:08',
  });
  factory Timings.fromMap(Map<String, dynamic> m) => Timings(
    imsak: m['imsak'] ?? '04:30',
    subuh: m['subuh'] ?? '04:42',
    terbit: m['terbit'] ?? '05:55',
    dhuha: m['dhuha'] ?? '06:20',
    dzuhur: m['dzuhur'] ?? '12:01',
    ashar: m['ashar'] ?? '15:20',
    maghrib: m['maghrib'] ?? '17:55',
    isya: m['isya'] ?? '19:08',
  );
  Map<String, dynamic> toMap() => {
    'imsak': imsak,
    'subuh': subuh,
    'terbit': terbit,
    'dhuha': dhuha,
    'dzuhur': dzuhur,
    'ashar': ashar,
    'maghrib': maghrib,
    'isya': isya,
  };
}

class PrayerLog {
  final String date, prayer, time, type;
  /// Bonus XP dipilih saat claim (0 = tidak ada, 15 = tepat waktu, 30 = berjamaah).
  /// Dipersist supaya unlogPrayer bisa mengembalikan jumlah yang persis.
  final int bonusXp;
  /// True saat log sunnah di-claim TELAT (lewat jendela waktu) dengan XP
  /// lebih kecil (sunnahCatchUpXp) — unlogPrayer harus balikin jumlaht yang
  /// persis, jadi ia perlu tahu log ini catch-up, bukan on-time.
  final bool catchUp;
  PrayerLog({
    required this.date,
    required this.prayer,
    required this.time,
    required this.type,
    this.bonusXp = 0,
    this.catchUp = false,
  });
  factory PrayerLog.fromMap(Map<String, dynamic> m) => PrayerLog(
    date: m['date'],
    prayer: m['prayer'],
    time: m['time'],
    type: m['type'],
    bonusXp: m['bonusXp'] ?? 0,
    catchUp: m['catchUp'] ?? false,
  );
  Map<String, dynamic> toMap() => {
    'date': date,
    'prayer': prayer,
    'time': time,
    'type': type,
    'bonusXp': bonusXp,
    'catchUp': catchUp,
  };
}

class StreakState {
  final int current, best;
  final String lastDate;
  final bool freezeAvailable;
  StreakState({
    this.current = 0,
    this.best = 0,
    this.lastDate = '',
    this.freezeAvailable = true,
  });
  StreakState copyWith({
    int? current,
    int? best,
    String? lastDate,
    bool? freezeAvailable,
  }) => StreakState(
    current: current ?? this.current,
    best: best ?? this.best,
    lastDate: lastDate ?? this.lastDate,
    freezeAvailable: freezeAvailable ?? this.freezeAvailable,
  );
  factory StreakState.fromMap(Map<String, dynamic> m) => StreakState(
    current: m['current'] ?? 0,
    best: m['best'] ?? 0,
    lastDate: m['lastDate'] ?? '',
    freezeAvailable: m['freezeAvailable'] ?? true,
  );
  Map<String, dynamic> toMap() => {
    'current': current,
    'best': best,
    'lastDate': lastDate,
    'freezeAvailable': freezeAvailable,
  };
}

/// Zikir counter — daily reset, persistent.
/// count = total tap hari ini (untuk quest/achievement);
/// counts = per-dzikir key→count; vibrate = preferensi haptic tap.
class ZikirCounter {
  final String date; // YYYY-MM-DD
  final int count;
  final Map<String, int> counts;
  final bool vibrate;
  const ZikirCounter({
    this.date = '',
    this.count = 0,
    this.counts = const {},
    this.vibrate = true,
  });
  ZikirCounter copyWith({
    String? date,
    int? count,
    Map<String, int>? counts,
    bool? vibrate,
  }) =>
      ZikirCounter(
        date: date ?? this.date,
        count: count ?? this.count,
        counts: counts ?? this.counts,
        vibrate: vibrate ?? this.vibrate,
      );
  factory ZikirCounter.fromMap(Map<String, dynamic> m) => ZikirCounter(
        date: m['date'] ?? '',
        count: m['count'] ?? 0,
        counts: (m['counts'] as Map?)
                ?.map((k, v) => MapEntry(k.toString(), v as int)) ??
            const {},
        vibrate: m['vibrate'] ?? true,
      );
  Map<String, dynamic> toMap() => {
        'date': date,
        'count': count,
        'counts': counts,
        'vibrate': vibrate,
      };
}

/// XP harian dari Quran (baca & dengar) — reset harian via date-check,
/// pola yang sama dengan ZikirCounter. Cap 3 claim per aktivitas per hari.
class QuranXpState {
  final String date; // YYYY-MM-DD
  final int readClaims;
  final int readMaxGlobal; // nomor ayat global (1..6236) tertinggi hari ini
  final int readAyatTotal; // ayat maju kumulatif hari ini

  const QuranXpState({
    this.date = '',
    this.readClaims = 0,
    this.readMaxGlobal = 0,
    this.readAyatTotal = 0,
  });
  QuranXpState copyWith({
    String? date,
    int? readClaims,
    int? readMaxGlobal,
    int? readAyatTotal,
  }) =>
      QuranXpState(
        date: date ?? this.date,
        readClaims: readClaims ?? this.readClaims,
        readMaxGlobal: readMaxGlobal ?? this.readMaxGlobal,
        readAyatTotal: readAyatTotal ?? this.readAyatTotal,
      );
  factory QuranXpState.fromMap(Map<String, dynamic> m) => QuranXpState(
        date: m['date'] ?? '',
        readClaims: m['readClaims'] ?? 0,
        readMaxGlobal: m['readMaxGlobal'] ?? 0,
        readAyatTotal: m['readAyatTotal'] ?? 0,
      );
  Map<String, dynamic> toMap() => {
        'date': date,
        'readClaims': readClaims,
        'readMaxGlobal': readMaxGlobal,
        'readAyatTotal': readAyatTotal,
      };
}

/// XP harian dari baca Hadis — +1 per hadis baru (dwell ≥5 dtk di detail),
/// cap [GameService.hadisReadDailyCap]/hari. Anti-farm: id unik per hari.
class HadisXpState {
  final String date; // YYYY-MM-DD
  final List<int> ids; // id hadis yang sudah dibayar hari ini
  final int claims; // XP yang sudah diberikan hari ini

  const HadisXpState({this.date = '', this.ids = const [], this.claims = 0});
  HadisXpState copyWith({String? date, List<int>? ids, int? claims}) =>
      HadisXpState(
        date: date ?? this.date,
        ids: ids ?? this.ids,
        claims: claims ?? this.claims,
      );
  factory HadisXpState.fromMap(Map<String, dynamic> m) => HadisXpState(
        date: m['date'] ?? '',
        ids: (m['ids'] as List?)?.map((e) => e as int).toList() ?? const [],
        claims: m['claims'] ?? 0,
      );
  Map<String, dynamic> toMap() => {'date': date, 'ids': ids, 'claims': claims};
}

class Quest {
  final String id, desc;
  final int xpReward, target, progress;
  final bool completed, claimed;
  Quest({
    required this.id,
    required this.desc,
    required this.xpReward,
    required this.target,
    required this.progress,
    required this.completed,
    required this.claimed,
  });
  Quest copyWith({int? progress, bool? completed, bool? claimed}) => Quest(
    id: id,
    desc: desc,
    xpReward: xpReward,
    target: target,
    progress: progress ?? this.progress,
    completed: completed ?? this.completed,
    claimed: claimed ?? this.claimed,
  );
  factory Quest.fromMap(Map<String, dynamic> m) => Quest(
    id: m['id'],
    desc: m['desc'],
    xpReward: m['xpReward'],
    target: m['target'],
    progress: m['progress'] ?? 0,
    completed: m['completed'] ?? false,
    claimed: m['claimed'] ?? false,
  );
  Map<String, dynamic> toMap() => {
    'id': id,
    'desc': desc,
    'xpReward': xpReward,
    'target': target,
    'progress': progress,
    'completed': completed,
    'claimed': claimed,
  };

  /// Desc untuk bahasa aktif. null → teks Indonesia di [desc].
  ///
  /// Sama polanya dengan AchievementDef.localizedDesc: teks hidup di ARB,
  /// [desc] tinggal fallback (dan sumber Indonesia saat render id).
  /// [desc] yang tersimpan di prefs tidak pernah dibaca UI lagi — hanya dipakai
  /// kalau id quest tidak dikenal jembatan (data lebih tua dari versi app).
  String localizedDesc(AppL10n l10n) =>
      questDesc(l10n, id, zikirGoal: GameService.zikirGoal) ?? desc;
}

class LevelInfo {
  final int level, xpInCurrentLevel, xpNeededForNextLevel;
  final double progress;
  LevelInfo({
    required this.level,
    required this.xpInCurrentLevel,
    required this.xpNeededForNextLevel,
    required this.progress,
  });
}

class GameState {
  final int xp, level;
  final Timings timings;
  final List<PrayerLog> prayerLog;
  final StreakState heroStreak;
  final Map<String, StreakState> perPrayerStreaks;
  final StreakState tilawahStreak;
  final List<Quest> quests;
  final String questDate;
  final String lastCheckedDate; // YYYY-MM-DD — last time dailyCheck ran
  final int comebackCount; // total streak recoveries
  final ZikirCounter zikirCounter; // daily zikir counter
  final QuranXpState quranXp; // daily Quran XP (read)
  final HadisXpState hadisXp; // daily Hadis XP (read)
  final List<String> rewards; // collected cosmetic reward names
  final String dailyChestOpenedDate; // YYYY-MM-DD last chest open ("" = never)
  final bool haidMode; // menstruation mode: streaks frozen
  final List<String> ownedCosmetics; // cosmetic ids owned (earned/free)
  final Map<String, String> equipped; // slot name -> cosmetic id
  final int freezeShields; // inventory freeze shield (dari daily chest), auto-pakai saat missed
  final List<String> freezeSavedDates; // tanggal yang diselamatkan shield (riwayat proteksi)
  final String highlightSwipeDate; // YYYY-MM-DD ("" = never)
  final int highlightSwipeMask; // bit per page set = page claimed today
  final String shareXpDate; // YYYY-MM-DD ("") = belum pernah share hari ini
  final int shareXpCount; // jumlah share yang SUDAH dapat XP hari ini (cap 3)
  /// Profil yang ikut di-sync: nickname + kota adzan.
  /// ponytail: avatar_path tidak di-sync (file lokal, path tidak berguna lintas device).
  final String nickname; // "" = default 'Muslim Warrior'
  final String cityId; // "" = belum set
  final String cityName; // "" = belum set
  /// Counter kumulatif seumur hidup (tidak reset harian) — untuk badge progresif.
  /// key: 'quran_ayat' | 'hadis' | 'zikir'
  final Map<String, int> lifeTotals;

  GameState({
    this.xp = 0,
    this.level = 1,
    Timings? timings,
    List<PrayerLog>? prayerLog,
    StreakState? heroStreak,
    Map<String, StreakState>? perPrayerStreaks,
    StreakState? tilawahStreak,
    List<Quest>? quests,
    this.questDate = '',
    this.lastCheckedDate = '',
    this.comebackCount = 0,
    ZikirCounter? zikirCounter,
    QuranXpState? quranXp,
    HadisXpState? hadisXp,
    this.rewards = const [],
    this.dailyChestOpenedDate = '',
    this.haidMode = false,
    this.ownedCosmetics = const [],
    this.equipped = const {},
    this.freezeShields = 0,
    List<String>? freezeSavedDates,
    this.highlightSwipeDate = '',
    this.highlightSwipeMask = 0,
    this.shareXpDate = '',
    this.shareXpCount = 0,
    this.nickname = '',
    this.cityId = '',
    this.cityName = '',
    Map<String, int>? lifeTotals,
  }) : timings = timings ?? Timings(),
       prayerLog = prayerLog ?? [],
       heroStreak = heroStreak ?? StreakState(),
       perPrayerStreaks = perPrayerStreaks ?? const {},
       tilawahStreak = tilawahStreak ?? StreakState(),
       quests = quests ?? const [],
       zikirCounter = zikirCounter ?? const ZikirCounter(),
       quranXp = quranXp ?? const QuranXpState(),
       hadisXp = hadisXp ?? const HadisXpState(),
       lifeTotals = lifeTotals ?? const {},
       freezeSavedDates = freezeSavedDates ?? [];

  GameState copyWith({
    int? xp,
    int? level,
    Timings? timings,
    List<PrayerLog>? prayerLog,
    StreakState? heroStreak,
    Map<String, StreakState>? perPrayerStreaks,
    StreakState? tilawahStreak,
    List<Quest>? quests,
    String? questDate,
    String? lastCheckedDate,
    int? comebackCount,
    ZikirCounter? zikirCounter,
    QuranXpState? quranXp,
    HadisXpState? hadisXp,
    List<String>? rewards,
    String? dailyChestOpenedDate,
    bool? haidMode,
    List<String>? ownedCosmetics,
    Map<String, String>? equipped,
    int? freezeShields,
    List<String>? freezeSavedDates,
    String? highlightSwipeDate,
    int? highlightSwipeMask,
    String? shareXpDate,
    int? shareXpCount,
    String? nickname,
    String? cityId,
    String? cityName,
    Map<String, int>? lifeTotals,
  }) => GameState(
    xp: xp ?? this.xp,
    level: level ?? this.level,
    timings: timings ?? this.timings,
    prayerLog: prayerLog ?? this.prayerLog,
    heroStreak: heroStreak ?? this.heroStreak,
    perPrayerStreaks: perPrayerStreaks ?? this.perPrayerStreaks,
    tilawahStreak: tilawahStreak ?? this.tilawahStreak,
    quests: quests ?? this.quests,
    questDate: questDate ?? this.questDate,
    lastCheckedDate: lastCheckedDate ?? this.lastCheckedDate,
    comebackCount: comebackCount ?? this.comebackCount,
    zikirCounter: zikirCounter ?? this.zikirCounter,
    quranXp: quranXp ?? this.quranXp,
    hadisXp: hadisXp ?? this.hadisXp,
    rewards: rewards ?? this.rewards,
    dailyChestOpenedDate: dailyChestOpenedDate ?? this.dailyChestOpenedDate,
    haidMode: haidMode ?? this.haidMode,
    ownedCosmetics: ownedCosmetics ?? this.ownedCosmetics,
    equipped: equipped ?? this.equipped,
    freezeShields: freezeShields ?? this.freezeShields,
    freezeSavedDates: freezeSavedDates ?? this.freezeSavedDates,
    highlightSwipeDate: highlightSwipeDate ?? this.highlightSwipeDate,
    highlightSwipeMask: highlightSwipeMask ?? this.highlightSwipeMask,
    shareXpDate: shareXpDate ?? this.shareXpDate,
    shareXpCount: shareXpCount ?? this.shareXpCount,
    nickname: nickname ?? this.nickname,
    cityId: cityId ?? this.cityId,
    cityName: cityName ?? this.cityName,
    lifeTotals: lifeTotals ?? this.lifeTotals,
  );

  factory GameState.fromMap(Map<String, dynamic> m) {
    final logList =
        (m['prayerLog'] as List?)
            ?.map((e) => PrayerLog.fromMap(e as Map<String, dynamic>))
            .toList() ??
        [];
    final questList =
        (m['quests'] as List?)
            ?.map((e) => Quest.fromMap(e as Map<String, dynamic>))
            .toList() ??
        [];
    final pstr = <String, StreakState>{};
    (m['perPrayerStreaks'] as Map<String, dynamic>?)?.forEach(
      (k, v) => pstr[k] = StreakState.fromMap(v as Map<String, dynamic>),
    );
    final rewardList = (m['rewards'] as List?)?.cast<String>() ?? [];
    final zikir = m['zikirCounter'] != null
        ? ZikirCounter.fromMap(m['zikirCounter'] as Map<String, dynamic>)
        : const ZikirCounter();
    final ownedList = (m['ownedCosmetics'] as List?)?.cast<String>() ?? [];
    final equippedMap =
        (m['equipped'] as Map?)?.map(
          (k, v) => MapEntry(k.toString(), v.toString()),
        ) ??
        <String, String>{};
    final xp = (m['xp'] as num?)?.toInt() ?? 0;
    return GameState(
      xp: xp,
      // ponytail: level SELALU turunan xp, jangan dibaca dari map. Restore
      // cloud yang menulis xp tanpa menghitung ulang level bikin level basi
      // (xp 10555 = lv 32 tapi tersimpan lv 31 → tab Profil beda dari Home).
      level: GameService.getLevelInfo(xp).level,
      timings: m['timings'] != null
          ? Timings.fromMap(m['timings'] as Map<String, dynamic>)
          : Timings(),
      prayerLog: logList,
      heroStreak: m['heroStreak'] != null
          ? StreakState.fromMap(m['heroStreak'] as Map<String, dynamic>)
          : null,
      perPrayerStreaks: pstr,
      tilawahStreak: m['tilawahStreak'] != null
          ? StreakState.fromMap(m['tilawahStreak'] as Map<String, dynamic>)
          : null,
      quests: questList,
      questDate: m['questDate'] ?? '',
      lastCheckedDate: m['lastCheckedDate'] ?? '',
      comebackCount: m['comebackCount'] ?? 0,
      freezeSavedDates:
          (m['freezeSavedDates'] as List?)?.cast<String>() ?? [],
      zikirCounter: zikir,
      quranXp: m['quranXp'] != null
          ? QuranXpState.fromMap(m['quranXp'] as Map<String, dynamic>)
          : null,
      hadisXp: m['hadisXp'] != null
          ? HadisXpState.fromMap(m['hadisXp'] as Map<String, dynamic>)
          : null,
      rewards: rewardList,
      dailyChestOpenedDate: m['dailyChestOpenedDate'] ?? '',
      haidMode: m['haidMode'] ?? false,
      ownedCosmetics: ownedList,
      equipped: equippedMap,
      freezeShields: m['freezeShields'] ?? 0,
      highlightSwipeDate: m['highlightSwipeDate'] ?? '',
      highlightSwipeMask: m['highlightSwipeMask'] ?? 0,
      shareXpDate: m['shareXpDate'] ?? '',
      shareXpCount: m['shareXpCount'] ?? 0,
      nickname: m['nickname'] ?? '',
      cityId: m['cityId'] ?? '',
      cityName: m['cityName'] ?? '',
      lifeTotals: (m['lifeTotals'] as Map?)
              ?.map((k, v) => MapEntry(k.toString(), v as int)) ??
          const {},
    );
  }
  Map<String, dynamic> toMap() => {
    'xp': xp,
    'level': level,
    'timings': timings.toMap(),
    'prayerLog': prayerLog.map((e) => e.toMap()).toList(),
    'heroStreak': heroStreak.toMap(),
    'perPrayerStreaks': perPrayerStreaks.map((k, v) => MapEntry(k, v.toMap())),
    'tilawahStreak': tilawahStreak.toMap(),
    'quests': quests.map((e) => e.toMap()).toList(),
    'questDate': questDate,
    'lastCheckedDate': lastCheckedDate,
    'comebackCount': comebackCount,
    'zikirCounter': zikirCounter.toMap(),
    'quranXp': quranXp.toMap(),
    'hadisXp': hadisXp.toMap(),
    'rewards': rewards,
    'dailyChestOpenedDate': dailyChestOpenedDate,
    'haidMode': haidMode,
    'ownedCosmetics': ownedCosmetics,
    'equipped': equipped,
    'freezeShields': freezeShields,
    'freezeSavedDates': freezeSavedDates,
    'highlightSwipeDate': highlightSwipeDate,
    'highlightSwipeMask': highlightSwipeMask,
    'shareXpDate': shareXpDate,
    'shareXpCount': shareXpCount,
    'nickname': nickname,
    'cityId': cityId,
    'cityName': cityName,
    'lifeTotals': lifeTotals,
  };
}

// ─── Game logic (port dari V3 GameViewModel) ───

class GameService {
  static const _key = 'game_state_v1';
  static const _installDateKey = 'first_install_date';
  static GameState _cache = GameState();
  static GameState get current => _cache;

  /// Tanggal instalasi pertama (YYYY-MM-DD) — ditulis sekali saat load().
  static String? firstInstallDate;

  /// Bump on every state write so passive tabs (Jadwal) rebuild their
  /// derived UI. Mirrors PrayerService.locationVersion pattern.
  static final ValueNotifier<int> stateVersion = ValueNotifier(0);
  static final _rng = Random();

  @visibleForTesting
  static void resetForTest() => _cache = GameState();

  @visibleForTesting
  static void setStateForTest(GameState s) => _cache = s;

  @visibleForTesting
  static int? debugChestRoll;
  @visibleForTesting
  static int? debugChestPickIndex;

  static Future<GameState> load() async {
    final p = await SharedPreferences.getInstance();
    // Tulis tanggal instal sekali; user lama dapat tanggal load pertama.
    firstInstallDate = p.getString(_installDateKey);
    if (firstInstallDate == null) {
      firstInstallDate = DateTime.now().toIso8601String().substring(0, 10);
      await p.setString(_installDateKey, firstInstallDate!);
    }
    final raw = p.getString(_key);
    var loaded = false;
    if (raw != null) {
      try {
        _cache = GameState.fromMap(jsonDecode(raw) as Map<String, dynamic>);
        loaded = true;
      } catch (e) {
        // ponytail: corrupt local → fall through to remote; notify Sentry
        await Sentry.captureException(e);
      }
    }
    if (!loaded) {
      // Fresh install or corrupt local — try Firestore
      final remote = await CloudSync.loadGame();
      if (remote != null) {
        _cache = GameState.fromMap(remote);
        await p.setString(_key, jsonEncode(remote));
      }
    } else {
      // Device ini berprogres jauh lebih rendah daripada cloud (mis. HP yang
      // sempat menimpa cloud dengan state kosong). Pulihkan dari cloud alih-alih
      // mendorong state rendah itu naik. Snapshot cloud sudah dibaca
      // `initWithUser` saat startup → tidak ada read tambahan di jalur normal.
      final cloudGame = CloudSync.knownCloudGame;
      final localXp = _cache.xp;
      if (cloudGame != null && isHistoryRegression(_cache.toMap(), cloudGame)) {
        final remote = await CloudSync.loadGame();
        if (remote != null) {
          final merged = pickRicherGame(_cache.toMap(), remote);
          _cache = GameState.fromMap(merged);
          await p.setString(_key, jsonEncode(merged));
          await Sentry.captureMessage(
            'GameService: progres lokal tertinggal ($localXp XP), '
            'dipulihkan dari cloud (${cloudGame['xp']} XP)',
            level: SentryLevel.warning,
          );
        }
      }
    }
    // ponytail: migrate legacy `rewards` → ownedCosmetics on every successful
    // load path (local hit or remote hit) so equip/unequip see up-to-date ownership.
    _cache = CosmeticService.migrateRewards(_cache);
    final restoredStreaks = backfillPrayerStreaks(_cache);
    if (!identical(restoredStreaks, _cache)) await _save(restoredStreaks);
    return _cache;
  }

  static Future<void> _save(GameState s) async {
    _cache = s;
    stateVersion.value++; // broadcast to passive listeners (Jadwal tab)
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(s.toMap()));
    CloudSync.saveGame(
      s.toMap(),
    ); // fire-and-forget, local is source of truth
    // Widget home screen: cermin siap-tampil dari state ini. Fire-and-forget,
    // dan tidak pernah melempar — kegagalan widget tidak boleh membatalkan simpan.
    unawaited(refreshWidget());
  }

  /// Jadwal 7 hari untuk widget, dipetakan ke daftar sholat siap-tampil.
  /// Diisi [WidgetSync] sekali sehari saat startup; null berarti widget hanya
  /// mengenal jadwal hari ini.
  static Map<String, List<Map<String, dynamic>>>? _widgetWeek;

  /// Tulis snapshot widget dari state saat ini, plus minta provider menggambar
  /// ulang lewat MethodChannel `ml/widget`.
  ///
  /// Dipanggil dari [_save], setelah load, dan saat jadwal 7 hari diperbarui.
  /// Tidak pernah melempar.
  static Future<void> refreshWidget() async {
    try {
      final l10n = lookupAppL10n(localeNotifier.effectiveLocale);
      await WidgetSnapshot.pushRaw(
        WidgetSnapshot.build(
          timings: _cache.timings,
          l10n: l10n,
          now: DateTime.now(),
          prayerLog: _cache.prayerLog,
          week: _widgetWeek,
        ),
      );
    } catch (_) {
      // Widget fitur tambahan; kegagalannya tidak boleh terlihat user.
    }
  }

  /// Ambil jadwal 7 hari untuk widget dari lokasi tersimpan.
  /// Mengembalikan jumlah hari yang didapat (0 = gagal semua).
  static Future<int> loadWidgetWeek() async {
    try {
      final loc = await PrayerService.loadLocation();
      if (loc == null) return 0;
      final week = await PrayerService.fetchWeek(
        cityId: loc.id,
        cityName: loc.name,
      );
      if (week.isEmpty) return 0;
      final l10n = lookupAppL10n(localeNotifier.effectiveLocale);
      // Hanya hari ini yang punya status done; hari lain belum dikerjakan
      // (dan memang tidak pernah ditampilkan sebagai riwayat di widget).
      final done = WidgetSnapshot.doneToday(_cache.prayerLog, DateTime.now());
      final todayKey = WidgetSnapshot.dateKey(DateTime.now());
      _widgetWeek = {
        for (final e in week.entries)
          e.key: WidgetSnapshot.prayersOf(
            Timings.fromMap(e.value),
            l10n,
            e.key == todayKey ? done : const {},
          ),
      };
      await refreshWidget();
      return week.length;
    } catch (_) {
      return 0;
    }
  }

  // ─── Cosmetics ───
  static Future<bool> equipCosmetic(
    CosmeticSlot slot,
    String id, {
    required bool isPro,
  }) async {
    final next = CosmeticService.equip(
      _cache,
      slot: slot,
      id: id,
      isPro: isPro,
    );
    if (next == null) return false;
    await _save(next);
    return true;
  }

  static Future<void> unequipCosmetic(CosmeticSlot slot) async {
    await _save(CosmeticService.unequip(_cache, slot));
  }

  static Future<void> reconcileCosmeticLapse({required bool isPro}) async {
    final next = CosmeticService.reconcileLapse(_cache, isPro: isPro);
    if (!identical(next, _cache)) await _save(next);
  }

  /// TEST/DEV ONLY — grant ownership without going through the daily chest.
  static Future<void> debugSeedOwned(List<String> ids) async {
    final owned = {..._cache.ownedCosmetics, ...ids}.toList();
    await _save(_cache.copyWith(ownedCosmetics: owned));
  }

  static Future<void> setTimings(Timings t) =>
      _save(_cache.copyWith(timings: t));

  /// Matikan haid: majukan lastCheckedDate ke hari ini supaya hari-hari haid
  /// (tanpa log) TIDAK dievaluasi sebagai missed saat runDailyCheck berikutnya.
  /// ponytail: fix P0 — haid freeze harus benar-benar freeze (tanpa rentang
  /// haid tersimpan, ini cukup; rentang penuh jika butuh granularity).
  static Future<void> setHaidMode(bool v) async {
    final cur = _cache;
    if (!v && cur.haidMode) {
      await _save(cur.copyWith(
        haidMode: v,
        lastCheckedDate: todayStr(),
      ));
    } else {
      await _save(cur.copyWith(haidMode: v));
    }
  }
  static bool get haidMode => _cache.haidMode;

  /// Freeze shield inventory (dari daily chest). Auto-pakai saat missed day:
  /// 1 shield = 1 hari aman (semua streak).
  static int get freezeShields => _cache.freezeShields;

  /// Update nickname (sync ke cloud via toMap).
  static Future<void> updateNickname(String nick) =>
      _save(_cache.copyWith(nickname: nick));

  /// Update kota adzan (sync ke cloud via toMap).
  static Future<void> updateLocation(String id, String name) =>
      _save(_cache.copyWith(cityId: id, cityName: name));

  // ─── XP / Level ───
  static int xpNeededForLevel(int level) =>
      (40 + 8 * level + 0.5 * level * level).round();

  static LevelInfo getLevelInfo(int cumulativeXp) {
    var lvl = 1;
    var temp = cumulativeXp;
    while (true) {
      final need = xpNeededForLevel(lvl);
      if (temp >= need) {
        temp -= need;
        lvl++;
      } else {
        return LevelInfo(
          level: lvl,
          xpInCurrentLevel: temp,
          xpNeededForNextLevel: need,
          progress: temp / need,
        );
      }
    }
  }

  static String getRankTitle(int level) {
    String roman(int n) =>
        const {1: 'I', 2: 'II', 3: 'III', 4: 'IV', 5: 'V'}[n] ?? '';
    if (level >= 1 && level <= 9) {
      final div = [5, 5, 4, 4, 3, 3, 2, 2, 1][level - 1];
      return 'Muslim Warrior ${roman(div)}';
    }
    if (level <= 19) return 'Muslim Elite ${roman(5 - ((level - 10) ~/ 2))}';
    if (level <= 29) return 'Muslim Master ${roman(5 - ((level - 20) ~/ 2))}';
    if (level <= 39) {
      return 'Muslim Grandmaster ${roman(5 - ((level - 30) ~/ 2))}';
    }
    if (level <= 59) return 'Muslim Epic ${roman(5 - ((level - 40) ~/ 4))}';
    if (level <= 79) return 'Muslim Legend ${roman(5 - ((level - 60) ~/ 4))}';
    if (level < 85) return 'Muslim Mythic';
    if (level < 90) return 'Muslim Mythic Honor';
    if (level < 95) return 'Muslim Mythic Glory';
    if (level < 100) return 'Muslim Mythic Immortal';
    return 'Muslim Mythic Immortal ★${level - 99}';
  }

  // ─── Time helpers ───
  static int _toMin(String t) {
    final p = t.split(':');
    if (p.length != 2) return 0;
    return (int.tryParse(p[0]) ?? 0) * 60 + (int.tryParse(p[1]) ?? 0);
  }

  static int minDiff(String a, String b) => (_toMin(a) - _toMin(b)).abs();
  static bool isBefore(String a, String b) => _toMin(a) < _toMin(b);
  static bool isAfter(String a, String b) => _toMin(a) > _toMin(b);
  static bool _isBetween(String now, String start, String end) {
    final n = _toMin(now), s = _toMin(start), e = _toMin(end);
    return n >= s && n < e;
  }

  static bool _isBetweenWrap(String now, String start, String end) {
    final n = _toMin(now), s = _toMin(start), e = _toMin(end);
    if (s <= e) return n >= s && n < e;
    return n >= s || n < e;
  }

  static String addMin(String t, int m) {
    final total = ((_toMin(t) + m) % 1440 + 1440) % 1440;
    return '${(total ~/ 60).toString().padLeft(2, '0')}:${(total % 60).toString().padLeft(2, '0')}';
  }

  // ponytail: test-only override for deterministic time. Production uses DateTime.now().
  static String? _testNowOverride;
  static void setTestNow(String? hhmm) => _testNowOverride = hhmm;
  static void clearTestNow() => _testNowOverride = null;

  static String nowHHmm() {
    if (_testNowOverride != null) return _testNowOverride!;
    final d = DateTime.now();
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  /// Local HP time: daily quests, logs, and streaks reset at 03.00.
  static String dailyDateKey(DateTime now) {
    final calendarDay = DateTime(now.year, now.month, now.day);
    final d = now.hour < 3
        ? calendarDay.subtract(const Duration(days: 1))
        : calendarDay;
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  static String todayStr() => dailyDateKey(DateTime.now());

  static String yesterdayStr() {
    final d = DateTime.parse(todayStr()).subtract(const Duration(days: 1));
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  // ─── Sunnah time-window (port V3) ───
  static bool _isTimeBetweenWrap(String now, String start, String end) {
    final n = _toMin(now), s = _toMin(start), e = _toMin(end);
    if (s <= e) return n >= s && n <= e;
    return n >= s || n <= e;
  }

  static bool isSunnahOnTime(String prayer, Timings t) {
    final now = nowHHmm();
    switch (prayer) {
      case 'dhuha':
        return isAfter(now, addMin(t.terbit, 15)) && isBefore(now, t.dzuhur);
      case 'tahajjud':
        return _isTimeBetweenWrap(now, t.isya, t.imsak);
      case 'rawatib_subuh_qobliyah':
        return isAfter(now, t.subuh) && isBefore(now, t.terbit);
      case 'rawatib_dzuhur_qobliyah':
        return isAfter(now, t.dzuhur) && isBefore(now, t.ashar);
      case 'rawatib_dzuhur_ba_diyyah':
        return isAfter(now, t.dzuhur) && isBefore(now, t.ashar);
      case 'rawatib_ashar_qobliyah':
        return isAfter(now, t.ashar) && isBefore(now, t.maghrib);
      case 'rawatib_maghrib_ba_diyyah':
        return isAfter(now, t.maghrib) && isBefore(now, t.isya);
      case 'rawatib_isya_ba_diyyah':
        // ponytail: pakai wrap-aware compare — addMin(isya, 300) bisa lewat
        // tengah malam (mis. Isya 19:30 → 00:30), isBefore polos akan false.
        return _isTimeBetweenWrap(now, t.isya, addMin(t.isya, 300));
      default:
        return true;
    }
  }

  /// Hint waktu sunnah. Teks dari ARB — sumbernya satu, sama dengan
  /// baris Bonus Quest di home (nama + keterangan baris itu juga ARB).
  static String sunnahHint(String prayer, AppL10n l10n) =>
      switch (prayer) {
        'dhuha' => l10n.homeSunnahHintDhuha,
        'tahajjud' => l10n.homeSunnahHintTahajjud,
        'rawatib_subuh_qobliyah' => l10n.homeSunnahHintQobliyahSubuh,
        'rawatib_dzuhur_qobliyah' => l10n.homeSunnahHintQobliyahDzuhur,
        'rawatib_dzuhur_ba_diyyah' => l10n.homeSunnahHintBadiyahDzuhur,
        'rawatib_ashar_qobliyah' => l10n.homeSunnahHintQobliyahAshar,
        'rawatib_maghrib_ba_diyyah' => l10n.homeSunnahHintBadiyahMaghrib,
        'rawatib_isya_ba_diyyah' => l10n.homeSunnahHintBadiyahIsya,
        _ => l10n.homeSunnahHintFallback,
      };

  /// Batas akhir quest wajib: semua quest terkunci jam 03:00 (saat hari
  /// berganti, lihat dailyDateKey). Subuh punya jendela sama dengan yang
  /// lain: adzan → 03:00; tidak ada lagi lock khusus 3 jam.
  static const wajibDayEndHHmm = '03:00';

  // Bonus XP saat claim sholat wajib — dipilih user di bottom sheet.
  static const timelyBonusXp = 15; // tepat waktu (≤30 menit)
  static const jamaahBonusXp = 30; // berjamaah

  /// XP sunnung claim TELAT (lewat jendela waktu) — lebih kecil dari on-time
  /// (15) supaya hadiah on-time selalu lebih baik; unlogPrayer baca flag
  /// `catchUp` di PrayerLog supaya xpLost sesuai.
  static const sunnahCatchUpXp = 10;

  // ponytail: test-only flag to bypass time-window for deterministic unit tests.
  static bool _testSkipTimeWindow = false;
  static void setTestSkipTimeWindow(bool skip) => _testSkipTimeWindow = skip;

  static bool isPrayerWindowOpen(String prayer, Timings t) {
    if (_testSkipTimeWindow) return true;
    final now = nowHHmm();
    // ponytail: jam 00:00–02:59 masih dihitung hari kemarin (dailyDateKey) —
    // bandingkan jam secara siklikal: terkunci di [03:00, adzan), terbuka
    // dari adzan sampai <03:00.
    final adzan = _adzanFor(prayer, t);
    if (adzan.isEmpty || _inLockedSiklik(now, adzan)) return false;
    return true;
  }

  /// Locked window: [lockStart, adzan) — wrap tengah malam kalau perlu.
  static bool _inLockedSiklik(String now, String adzan) {
    final n = _toMin(now), a = _toMin(adzan), s = _toMin(wajibDayEndHHmm);
    if (s < a) return n >= s && n < a;
    return n >= s || n < a;
  }

  /// Alasan quest wajib terkunci — dipakai untuk toast di UI.
  static String wajibLockHint(String prayer, Timings t, AppL10n l10n) {
    final adzan = _adzanFor(prayer, t);
    final name = switch (prayer) {
      'subuh' => l10n.prayerSubuh,
      'dzuhur' => l10n.prayerDzuhur,
      'ashar' => l10n.prayerAshar,
      'maghrib' => l10n.prayerMaghrib,
      'isya' => l10n.prayerIsya,
      _ => prayer,
    };
    if (adzan.isNotEmpty && isBefore(nowHHmm(), adzan)) {
      return l10n.homeLockBeforeTime(name, adzan);
    }
    // Semua wajib (termasuk Subuh) terkunci hanya di [03:00, adzan):
    // setelah adzan lewat, satu-satunya alasan terkunci adalah udah pernah
    // di luar jendela hari — teksnya sama dengan wajib lain.
    return l10n.homeLockAfterTime(name);
  }

  static bool isCurrentOrUpcoming(String prayer, Timings t) {
    final now = nowHHmm();
    final wajib = [
      ('subuh', t.subuh),
      ('dzuhur', t.dzuhur),
      ('ashar', t.ashar),
      ('maghrib', t.maghrib),
      ('isya', t.isya),
    ];
    for (final (name, time) in wajib) {
      if (name == prayer) return isAfter(time, now);
    }
    return false;
  }

  static StreakState _updStreak(StreakState s, String today, String yest) {
    if (s.lastDate == today) return s;
    final cur = s.lastDate == yest ? s.current + 1 : 1;
    return StreakState(
      current: cur,
      best: cur > s.best ? cur : s.best,
      lastDate: today,
    );
  }

  /// Rebuilds missing legacy streak entries from existing prayer logs.
  /// ponytail: heal — untuk tiap salat ambil yang lebih kaya dari (nilai
  /// tersimpan, nilai yang dihitung dari prayerLog). Dipanggil tiap load(),
  /// jadi streak yang terlanjur 0/1 akibat sync/reinstall diperbaiki otomatis
  /// dari riwayat — tanpa tombol manual.
  static GameState backfillPrayerStreaks(GameState state) {
    final restored = Map<String, StreakState>.from(state.perPrayerStreaks);
    var changed = false;

    for (final prayer in wajibList) {
      final saved = restored[prayer];

      final dates =
          state.prayerLog
              .where((log) => log.prayer == prayer && log.type == 'wajib')
              .map((log) => log.date)
              .where((date) => DateTime.tryParse(date) != null)
              .toSet()
              .toList()
            ..sort();
      if (dates.isEmpty) continue;

      var current = 1;
      var best = 1;
      for (var i = 1; i < dates.length; i++) {
        final previous = DateTime.parse(dates[i - 1]);
        final date = DateTime.parse(dates[i]);
        current = date.difference(previous).inDays == 1 ? current + 1 : 1;
        if (current > best) best = current;
      }

      final fromLog = StreakState(
        current: current,
        best: best,
        lastDate: dates.last,
      );
      final hasSaved = saved != null &&
          (saved.current > 0 || saved.best > 0 || saved.lastDate.isNotEmpty);
      final healed = hasSaved ? _richerOf(saved, fromLog) : fromLog;
      if (!hasSaved ||
          healed.current != saved.current ||
          healed.best != saved.best) {
        restored[prayer] = healed;
        changed = true;
      }
    }

    return changed ? state.copyWith(perPrayerStreaks: restored) : state;
  }

  /// Streak yang lebih kaya menang: current terbesar; kalau sama, best
  /// terbesar; kalau sama, lastDate paling baru. (Sama dgn _pickRicherStreak
  /// di backup_merge.dart — duplikasi kecil biar game_service tetap mandiri.)
  static StreakState _richerOf(StreakState a, StreakState b) {
    if (a.current != b.current) return a.current > b.current ? a : b;
    if (a.best != b.best) return a.best > b.best ? a : b;
    return a.lastDate.compareTo(b.lastDate) > 0 ? a : b;
  }

  /// Restores one wajib-prayer streak after today's log is removed.
  /// ponytail: fix P2 — jika lastDate==today (streak di-update hari ini oleh
  /// log yang sekarang dihapus), jangan decrement: streak riwayat tidak
  /// berubah hanya karena unlog, dan _updStreak besok tetap +1 dari sini.
  static StreakState restorePrayerStreakAfterUnlog(
    Iterable<PrayerLog> logs,
    String prayer, {
    StreakState? previous,
  }) {
    final saved = previous ?? StreakState();
    final previousDate = logs
        .where((log) => log.prayer == prayer && log.type == 'wajib')
        .map((log) => log.date)
        .fold<String>('', (latest, date) => date.compareTo(latest) > 0 ? date : latest);
    if (saved.lastDate == todayStr()) {
      // Unlog hanya menghapus log hari ini; streak hari ini tidak dicabut.
      return saved;
    }
    return saved.copyWith(
      current: (saved.current - 1).clamp(0, 999999),
      lastDate: previousDate,
    );
  }

  /// ponytail: Jumat weekly streak — 7-day gap check instead of yesterday.
  static StreakState _updWeeklyStreak(StreakState s, String today) {
    if (s.lastDate == today) return s;
    if (s.lastDate.isEmpty) {
      return StreakState(
        current: 1,
        best: s.best > 0 ? s.best : 1,
        lastDate: today,
      );
    }
    try {
      final diff = DateTime.parse(
        today,
      ).difference(DateTime.parse(s.lastDate)).inDays;
      final cur = diff == 7 ? s.current + 1 : 1;
      return StreakState(
        current: cur,
        best: cur > s.best ? cur : s.best,
        lastDate: today,
      );
    } catch (_) {
      return StreakState(
        current: 1,
        best: s.best > 0 ? s.best : 1,
        lastDate: today,
      );
    }
  }

  static bool _isFriday(String dateStr) {
    try {
      return DateTime.parse(dateStr).weekday == DateTime.friday;
    } catch (_) {
      return false;
    }
  }

  static String _adzanFor(String prayer, Timings t) => switch (prayer) {
    'subuh' => t.subuh,
    'dzuhur' => t.dzuhur,
    'ashar' => t.ashar,
    'maghrib' => t.maghrib,
    'isya' => t.isya,
    _ => '',
  };

  /// Mengembalikan sholat yang sedang aktif (wajib atau sunnah Dhuha).
  /// Kalau tidak ada wajib yang aktif, tampilkan next wajib atau Dhuha.
  /// [l10n] wajib: label HUD ikut bahasa aktif, bukan literal Indonesia.
  static ({String name, String time, String label, bool isSunnah})
  currentPrayerInfo(Timings t, AppL10n l10n) {
    final now = nowHHmm();
    if (_isBetween(now, t.subuh, t.terbit)) {
      return (
        name: 'Subuh',
        time: t.subuh,
        label: l10n.jdPageTitle,
        isSunnah: false,
      );
    }
    if (_isBetween(now, t.dzuhur, t.ashar)) {
      return (
        name: 'Dzuhur',
        time: t.dzuhur,
        label: l10n.jdPageTitle,
        isSunnah: false,
      );
    }
    if (_isBetween(now, t.ashar, t.maghrib)) {
      return (
        name: 'Ashar',
        time: t.ashar,
        label: l10n.jdPageTitle,
        isSunnah: false,
      );
    }
    if (_isBetween(now, t.maghrib, t.isya)) {
      return (
        name: 'Maghrib',
        time: t.maghrib,
        label: l10n.jdPageTitle,
        isSunnah: false,
      );
    }
    if (_isBetweenWrap(now, t.isya, t.subuh)) {
      return (
        name: 'Isya',
        time: t.isya,
        label: l10n.jdPageTitle,
        isSunnah: false,
      );
    }
    if (_isBetween(now, t.terbit, t.dzuhur)) {
      return (
        name: 'Dhuha',
        time: t.dhuha,
        label: l10n.homeLabelSunnahDhuha,
        isSunnah: true,
      );
    }
    // Fallback: seharusnya tidak terjadi.
    return (
      name: 'Subuh',
      time: t.subuh,
      label: l10n.homeLabelMenujuWaktu,
      isSunnah: false,
    );
  }

  /// Re-evaluate daily quest progress from today's prayer logs + zikir count.
  /// Preserves claimed quests (they stay as-is).
  /// Hanya untuk tes: evaluasi quest di atas state & log yang disuntik.
  @visibleForTesting
  static List<Quest> progressQuestsForTest(
    GameState state,
    Timings t,
  ) {
    final quests = state.quests.isNotEmpty
        ? state.quests
        : generateQuestPool();
    return _reevaluateQuests(
      quests,
      state.prayerLog,
      state.heroStreak,
      t,
      state.zikirCounter.count,
    );
  }

  static List<Quest> _reevaluateQuests(
    List<Quest> current,
    List<PrayerLog> logs,
    StreakState hero,
    Timings t,
    int zikirToday,
  ) {
    final today = todayStr();
    final todayLogs = logs.where((l) => l.date == today).toList();
    final wajibLogs = todayLogs
        .where((l) => wajibList.contains(l.prayer))
        .toList();

    PrayerLog? findLog(String prayer) {
      for (final l in todayLogs) {
        if (l.prayer == prayer) return l;
      }
      return null;
    }

    return current.map((q) {
      if (q.claimed) return q;
      var prog = 0;
      var done = false;
      switch (q.id) {
        case 'quest_subuh_tepat':
          final subuhLog = findLog('subuh');
          if (subuhLog != null &&
              t.subuh.isNotEmpty &&
              minDiff(subuhLog.time, t.subuh) <= 30) {
            prog = 1;
            done = true;
          }
          break;
        case 'quest_five_rings':
          if (wajibList.every((p) => todayLogs.any((l) => l.prayer == p))) {
            prog = 1;
            done = true;
          }
          break;
        case 'quest_timely_prayers':
          // Ambang menit dihapus (≤10 terlalu ketat): progres dari tombol
          // log sholat wajib, bebas waktu — targetnya disiplin, bukan presisi.
          prog = wajibLogs.length.clamp(0, 3);
          done = prog >= 3;
          break;
        case 'quest_dhuha_before_dzuhur':
          final dhuhaLog = findLog('dhuha');
          if (dhuhaLog != null && isBefore(dhuhaLog.time, t.dzuhur)) {
            prog = 1;
            done = true;
          }
          break;
        case 'quest_rawatib_two':
          final cnt = todayLogs
              .where((l) => l.prayer.startsWith('rawatib'))
              .length;
          prog = cnt.clamp(0, 2);
          done = cnt >= 2;
          break;
        case 'quest_hero_streak_7':
          prog = hero.current.clamp(0, 7);
          done = hero.current >= 7;
          break;
        case 'quest_dzuhur_tepat':
          final dzuhurLog = findLog('dzuhur');
          if (dzuhurLog != null &&
              t.dzuhur.isNotEmpty &&
              minDiff(dzuhurLog.time, t.dzuhur) <= 30) {
            prog = 1;
            done = true;
          }
          break;
        case 'quest_maghrib_tepat':
          final maghribLog = findLog('maghrib');
          if (maghribLog != null &&
              t.maghrib.isNotEmpty &&
              minDiff(maghribLog.time, t.maghrib) <= 30) {
            prog = 1;
            done = true;
          }
          break;
        case 'quest_isya_hadir':
          if (findLog('isya') != null) {
            prog = 1;
            done = true;
          }
          break;
        case 'quest_any_three':
          prog = wajibLogs.length.clamp(0, 3);
          done = wajibLogs.length >= 3;
          break;
        case 'quest_subuh_isya':
          prog =
              (findLog('subuh') != null ? 1 : 0) +
              (findLog('isya') != null ? 1 : 0);
          done = prog >= 2;
          break;
        case 'quest_one_sunnah':
          final cnt = todayLogs
              .where(
                (l) => l.type == 'sunnah' || l.prayer.startsWith('rawatib'),
              )
              .length;
          prog = cnt.clamp(0, 1);
          done = cnt >= 1;
          break;
        case 'quest_rawatib_one':
          final cnt = todayLogs
              .where((l) => l.prayer.startsWith('rawatib'))
              .length;
          prog = cnt.clamp(0, 1);
          done = cnt >= 1;
          break;
        case 'quest_zikir_33':
          prog = zikirToday.clamp(0, 33);
          done = zikirToday >= 33;
          break;
        case 'quest_zikir_goal':
          prog = zikirToday.clamp(0, zikirGoal);
          done = zikirToday >= zikirGoal;
          break;
        case 'quest_quran_10ayat':
          prog = quranAyatToday.clamp(0, 10);
          done = quranAyatToday >= 10;
          break;
        case 'quest_hadis_3':
          prog = hadisReadToday.clamp(0, 3);
          done = hadisReadToday >= 3;
          break;
        case 'quest_dzikir_33_subuh':
          prog = (zikirCountsToday['subhanallah'] ?? 0).clamp(0, 33);
          done = (zikirCountsToday['subhanallah'] ?? 0) >= 33;
          break;
        case 'quest_quran_1halaman':
          prog = quranAyatToday.clamp(0, 20);
          done = quranAyatToday >= 20;
          break;
        case 'quest_hadis_5':
          prog = hadisReadToday.clamp(0, 5);
          done = hadisReadToday >= 5;
          break;
        case 'quest_berjamaah_1':
          final cnt = todayLogs.where((l) => l.bonusXp == jamaahBonusXp).length;
          prog = cnt.clamp(0, 1);
          done = cnt >= 1;
          break;
      }
      return q.copyWith(progress: prog, completed: done);
    }).toList();
  }

  // ─── Log prayer (core V3 logic) ───
  /// Returns (newState, xpGained, levelsGained) or null if rejected (already logged / not on time).
  static (GameState, int, int)? logPrayer(
    GameState state,
    String prayer,
    String type, {
    int bonusXp = 0,
    bool catchUp = false,
  }) {
    final today = todayStr();
    final yest = yesterdayStr();
    final now = nowHHmm();

    if (state.prayerLog.any((l) => l.date == today && l.prayer == prayer)) {
      return null;
    }

    // ponytail: catch-up membolehkan sunnah telat klaim (XP lebih kecil) —
    // pintu terpisah dari on-time; default (catchUp=false) tetap menolak telat.
    if (type == 'sunnah' &&
        !catchUp &&
        !isSunnahOnTime(prayer, state.timings)) {
      return null;
    }

    if (type == 'wajib' &&
        !_testSkipTimeWindow &&
        !isPrayerWindowOpen(prayer, state.timings)) {
      return null;
    }

    final newLog = PrayerLog(
      date: today,
      prayer: prayer,
      time: now,
      type: type,
      bonusXp: bonusXp,
      catchUp: catchUp,
    );
    final updatedLogs = [...state.prayerLog, newLog];

    var xpGained = switch (prayer) {
      'subuh' => 30,
      'dzuhur' => 20,
      'ashar' => 20,
      'maghrib' => 25,
      'isya' => 25,
      // sunnah: on-time 15, catch-up lebih kecil (critique konsep hadiah
      // on-time selalu kembali lebih baik daripada telat).
      _ => catchUp ? sunnahCatchUpXp : 15,
    };

    final isHeroCompletor =
        type == 'wajib' &&
        wajibList.every(
          (p) =>
              p == prayer ||
              updatedLogs.any((l) => l.date == today && l.prayer == p),
        );
    if (isHeroCompletor) xpGained += 50;

    // Bonus XP (tepat waktu / berjamaah) dipilih user saat claim — menggantikan
    // auto +15 lama yang dulu dihitung dari timestamp tap.
    xpGained += bonusXp;

    final oldInfo = getLevelInfo(state.xp);
    final newInfo = getLevelInfo(state.xp + xpGained);
    final levelsGained = newInfo.level - oldInfo.level;

    var hero = state.heroStreak;
    var pstr = Map<String, StreakState>.from(state.perPrayerStreaks);
    var tilawah = state.tilawahStreak;

    if (type == 'wajib' && wajibList.contains(prayer)) {
      pstr[prayer] = _updStreak(pstr[prayer] ?? StreakState(), today, yest);
    }
    // Jumat: weekly streak additional to dzuhur
    if (type == 'wajib' && prayer == 'dzuhur' && _isFriday(today)) {
      pstr['jumat'] = _updWeeklyStreak(pstr['jumat'] ?? StreakState(), today);
    }
    if (isHeroCompletor) hero = _updStreak(hero, today, yest);
    if (prayer == 'tilawah') tilawah = _updStreak(tilawah, today, yest);

    // Update quest progress — satu sumber logika di _reevaluateQuests,
    // supaya semua quest (termasuk yang baru) terlacak dari jalur mana pun.
    final zikirNow = state.zikirCounter.date == today
        ? state.zikirCounter.count
        : 0;
    final quests = _reevaluateQuests(
      state.quests,
      updatedLogs,
      hero,
      state.timings,
      zikirNow,
    );

    final newState = state.copyWith(
      xp: state.xp + xpGained,
      level: newInfo.level,
      prayerLog: updatedLogs,
      heroStreak: hero,
      perPrayerStreaks: pstr,
      tilawahStreak: tilawah,
      quests: quests,
    );
    return (newState, xpGained, levelsGained);
  }

  /// Antrean popup "side quest selesai" global — diisi auto-claim di bawah,
  /// ditampilkan satu titik oleh SideQuestAnnouncerOverlay (DashboardShell).
  /// Entry: (key prayer, levelsGained dari claim +15 XP-nya).
  static final ValueNotifier<List<(String, int)>> pendingSideQuests =
      ValueNotifier(const []);

  static void _announceSideQuest(String prayer, int levelsGained) {
    pendingSideQuests.value = [
      ...pendingSideQuests.value,
      (prayer, levelsGained),
    ];
  }

  static Future<(GameState, int, int)?> logPrayerAsync(
    String prayer,
    String type, {
    int bonusXp = 0,
    bool catchUp = false,
  }) async {
    final res = logPrayer(_cache, prayer, type, bonusXp: bonusXp, catchUp: catchUp);
    if (res == null) return null;
    await _save(res.$1);
    await refreshBadges(); // check badge unlock
    return (current, res.$2, res.$3);
  }

  static Future<GameState> unlogPrayer(String prayer) async {
    final today = todayStr();
    final logItem = _cache.prayerLog
        .where((l) => l.date == today && l.prayer == prayer)
        .firstOrNull;
    if (logItem == null) return _cache;

    var xpLost = switch (prayer) {
      'subuh' => 30,
      'dzuhur' => 20,
      'ashar' => 20,
      'maghrib' => 25,
      'isya' => 25,
      // Symmetric dgn logPrayer: sunnah catch-up yang di-unlog balikin
      // jumlaht yang sama (10, bukan 15).
      _ => logItem.catchUp ? sunnahCatchUpXp : 15,
    };

    // Apakah sebelum unlog ini 5/5 sudah lengkap? Kalau iya, prayer ini yang
    // memicu hero bonus +50 XP dan hero streak. ponytail: gate on type — sunnah
    // unlog must not steal the wajib hero bonus / streak. Was bug: any unlog
    // with 5 wajib logged added 50 + decremented hero streak.
    final wasFullBefore =
        logItem.type == 'wajib' &&
        wajibList.every(
          (p) => _cache.prayerLog.any((l) => l.date == today && l.prayer == p),
        );
    if (wasFullBefore) xpLost += 50;

    // Kembalikan bonus XP (tepat waktu / berjamaah) yang dipilih saat claim.
    xpLost += logItem.bonusXp;

    final newXp = (_cache.xp - xpLost).clamp(0, 999999);
    final newInfo = getLevelInfo(newXp);
    final updatedLogs = _cache.prayerLog
        .where((l) => !(l.date == today && l.prayer == prayer))
        .toList();

    // Revert streaks (hanya untuk hari ini, karena unlogPrayer V1 hanya hari ini)
    var hero = _cache.heroStreak;
    var pstr = Map<String, StreakState>.from(_cache.perPrayerStreaks);
    var tilawah = _cache.tilawahStreak;

    if (logItem.type == 'wajib' && wajibList.contains(prayer)) {
      pstr[prayer] = restorePrayerStreakAfterUnlog(
        updatedLogs,
        prayer,
        previous: pstr[prayer],
      );
      // Unlog dzuhur hari Jumat → kembalikan streak mingguan jumat.
      if (prayer == 'dzuhur' &&
          _isFriday(today) &&
          pstr['jumat'] != null &&
          pstr['jumat']!.lastDate == today) {
        final j = pstr['jumat']!;
        final prevJumat = updatedLogs
            .where((l) => l.prayer == 'dzuhur' && _isFriday(l.date))
            .map((l) => l.date)
            .fold<String>('', (a, b) => b.compareTo(a) > 0 ? b : a);
        pstr['jumat'] = j.copyWith(
          current: (j.current - 1).clamp(0, 999999),
          lastDate: prevJumat,
        );
      }
    }
    if (wasFullBefore) {
      hero = hero.copyWith(
        current: (hero.current - 1).clamp(0, 999999),
        lastDate: '',
      );
    }
    if (prayer == 'tilawah') {
      tilawah = tilawah.copyWith(
        current: (tilawah.current - 1).clamp(0, 999999),
        lastDate: '',
      );
    }

    final quests = _reevaluateQuests(
      _cache.quests,
      updatedLogs,
      hero,
      _cache.timings,
      zikirCountToday,
    );

    final newState = _cache.copyWith(
      xp: newXp,
      level: newInfo.level,
      prayerLog: updatedLogs,
      heroStreak: hero,
      perPrayerStreaks: pstr,
      tilawahStreak: tilawah,
      quests: quests,
    );
    await _save(newState);
    await refreshBadges(); // re-evaluate after unlog
    return current;
  }

  /// Claim a completed quest. Returns new state and number of levels gained.
  static Future<(GameState, int)> claimQuest(String questId) async {
    final q = _cache.quests.where((x) => x.id == questId).firstOrNull;
    if (q == null || !q.completed || q.claimed) return (_cache, 0);
    final oldInfo = getLevelInfo(_cache.xp);
    final quests = _cache.quests
        .map((x) => x.id == questId ? x.copyWith(claimed: true) : x)
        .toList();
    final newXp = _cache.xp + q.xpReward;
    final newInfo = getLevelInfo(newXp);
    // Counter lifetime quest selesai (statistik profil).
    final lifeTotals = Map<String, int>.from(_cache.lifeTotals);
    lifeTotals['quest_done'] = (lifeTotals['quest_done'] ?? 0) + 1;
    final newState = _cache.copyWith(
      xp: newXp,
      level: newInfo.level,
      quests: quests,
      lifeTotals: lifeTotals,
    );
    await _save(newState);
    await refreshBadges(); // level-up may unlock mythic_reached
    return (current, newInfo.level - oldInfo.level);
  }

  /// Add arbitrary XP (e.g. from learning modules). Returns new state + levelsGained.
  static Future<(GameState, int)> addXp(int amount) async {
    final oldInfo = getLevelInfo(_cache.xp);
    final newInfo = getLevelInfo(_cache.xp + amount);
    final newState = _cache.copyWith(
      xp: _cache.xp + amount,
      level: newInfo.level,
    );
    await _save(newState);

    // Meta App Events: naik level = AchieveLevel. Di sini (bukan di pemanggil)
    // supaya semua sumber XP otomatis terlapor. Fail di dalam, tak pernah
    // mengganggu game logic.
    if (newInfo.level > oldInfo.level) {
      MetaAppEvents.achievedLevel(newInfo.level);
    }
    return (newState, newInfo.level - oldInfo.level);
  }

  // ─── Quest generation (pool 15, pick 5, rotasi harian) ───
  static List<Quest> generateQuestPool() {
    final pool = [
      Quest(
        id: 'quest_subuh_tepat',
        desc: 'Sholat Subuh tepat waktu (≤30 menit setelah adzan)',
        xpReward: 50,
        target: 1,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_five_rings',
        desc: 'Lengkapin 5/5 sholat hari ini',
        xpReward: 100,
        target: 1,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_timely_prayers',
        desc: 'Sholat 3x hari ini (bebas waktu)',
        xpReward: 60,
        target: 3,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_dhuha_before_dzuhur',
        desc: 'Sholat Dhuha sebelum Dzuhur',
        xpReward: 40,
        target: 1,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_rawatib_two',
        desc: 'Rawatib 2x hari ini',
        xpReward: 45,
        target: 2,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_dzuhur_tepat',
        desc: 'Sholat Dzuhur tepat waktu (≤30 menit setelah adzan)',
        xpReward: 40,
        target: 1,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_maghrib_tepat',
        desc: 'Sholat Maghrib tepat waktu (≤30 menit setelah adzan)',
        xpReward: 40,
        target: 1,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_isya_hadir',
        desc: 'Jangan lewatkan sholat Isya malam ini',
        xpReward: 30,
        target: 1,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_any_three',
        desc: 'Kerjakan 3 sholat wajib hari ini (bebas yang mana)',
        xpReward: 50,
        target: 3,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_subuh_isya',
        desc: 'Kunci dua ujung hari: Subuh + Isya',
        xpReward: 60,
        target: 2,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_one_sunnah',
        desc: 'Kerjakan 1 sholat sunnah apa saja hari ini',
        xpReward: 30,
        target: 1,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_rawatib_one',
        desc: 'Rawatib 1x hari ini (qobliyah/ba\'diyah bebas)',
        xpReward: 25,
        target: 1,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_zikir_33',
        desc: 'Zikir 33x lewat tombol Daily Zikir',
        xpReward: 30,
        target: 33,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_zikir_goal',
        desc: 'Tuntaskan Daily Zikir sampai $zikirGoal', // ARB: quest_zikir_goal_desc
        xpReward: 60,
        target: zikirGoal,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_quran_10ayat',
        desc: 'Baca Quran 10 ayat hari ini',
        xpReward: 30,
        target: 10,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_hadis_3',
        desc: 'Baca 3 hadis hari ini (≥5 dtk tiap hadis)',
        xpReward: 30,
        target: 3,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_dzikir_33_subuh',
        desc: 'Dzikir Subhanallah 33x (tasbih setelah sholat)',
        xpReward: 25,
        target: 33,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_quran_1halaman',
        desc: 'Baca Quran 20 ayat (≈1 halaman mushaf)',
        xpReward: 50,
        target: 20,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_hadis_5',
        desc: 'Baca 5 hadis hari ini (≥5 dtk tiap hadis)',
        xpReward: 50,
        target: 5,
        progress: 0,
        completed: false,
        claimed: false,
      ),
      Quest(
        id: 'quest_berjamaah_1',
        desc: 'Sholat berjamaah 1x hari ini (pilih bonus berjamaah saat claim)',
        xpReward: 40,
        target: 1,
        progress: 0,
        completed: false,
        claimed: false,
      ),
    ];
    if (_cache.heroStreak.current >= 6) {
      pool.add(
        Quest(
          id: 'quest_hero_streak_7',
          desc: 'Pertahanin Hero Streak 7 hari! 🔥',
          xpReward: 200,
          target: 7,
          progress: _cache.heroStreak.current,
          completed: _cache.heroStreak.current >= 7,
          claimed: false,
        ),
      );
    }
    // Rotasi harian deterministik: seed dari tanggal → kombinasi 5 quest
    // beda tiap hari, tapi stabil sepanjang hari yang sama (gak bisa
    // di-reroll dengan restart app).
    pool.shuffle(Random(todayStr().hashCode));
    return pool.take(5).toList();
  }

  // ─── Achievement/medali — badge system lama dimerge ke AchievementService ───
  // badgeDefs/evaluateBadges dihapus (2026-08): semua ladder akumulasi jadi
  // medali di AchievementService (defs + _condition). Data lama user aman —
  // kondisi diturunkan ulang dari prayerLog/lifeTotals yang persist.
  // Alias dipertahankan supaya call site lama tak berubah.
  static Future<void> refreshBadges() => AchievementService.refresh();

  // ─── Zikir counter (daily reset, persistent) ───
  static const zikirGoal = 100;

  /// Side quest "Baca Quran" selesai otomatis setelah sekian ayat maju/hari.
  static const quranSideQuestAyat = 10;

  // ─── Hadis XP (harian, auto-grant, capped — tanpa UI) ───
  // +1 per hadis baru yang dibaca ≥5 dtk di detail. Cap 10/hari.
  // Anti-farm: id hadis unik per hari; dwell ditegakkan di HadisDetailScreen.
  static const hadisReadDailyCap = 10;

  /// Side quest "Belajar Hadis": sekian hadis (dwell ≥5 dtk) per hari.
  static const hadisSideQuestTarget = 5;

  /// Hadis yang sudah terbaca (≥5 dtk) hari ini — untuk progress UI.
  static int get hadisReadToday {
    final h = _cache.hadisXp;
    return h.date == todayStr() ? h.ids.length : 0;
  }

  /// Catat hadis selesai dibaca (dipanggil setelah dwell 5 dtk tercapai).
  /// +1 XP per id baru, cap harian; 5 hadis → auto-claim side quest (+15 XP).
  static Future<void> noteHadisRead(int id) async {
    final today = todayStr();
    var h = _cache.hadisXp;
    if (h.date != today) h = const HadisXpState(); // reset harian
    if (h.ids.contains(id)) return;

    final ids = [...h.ids, id];
    final claim = h.claims < hadisReadDailyCap ? 1 : 0;
    final newInfo = getLevelInfo(_cache.xp + claim);
    _bumpLife('hadis');
    await _save(_cache.copyWith(
      xp: _cache.xp + claim,
      level: newInfo.level,
      hadisXp: h.copyWith(date: today, ids: ids, claims: h.claims + claim),
    ));
    await refreshBadges(); // hadis ladder may unlock

    // Auto-claim side quest "Belajar Hadis" saat 5 hadis terbaca.
    if (ids.length >= hadisSideQuestTarget &&
        !isPrayerCheckedToday('hadis5')) {
      final lvBefore = _cache.level;
      await logPrayerAsync('hadis5', 'side');
      _announceSideQuest('hadis5', _cache.level - lvBefore);
    }
  }

  /// Today's zikir count (resets if date changed).
  static int get zikirCountToday {
    final today = todayStr();
    return _cache.zikirCounter.date == today ? _cache.zikirCounter.count : 0;
  }

  /// Per-dzikir count hari ini (untuk progress ring di layar dzikir).
  static Map<String, int> get zikirCountsToday {
    final today = todayStr();
    return _cache.zikirCounter.date == today
        ? _cache.zikirCounter.counts
        : const {};
  }

  static bool get zikirVibrate => _cache.zikirCounter.vibrate;

  static Future<void> setZikirVibrate(bool v) async {
    await _save(
        _cache.copyWith(zikirCounter: _cache.zikirCounter.copyWith(vibrate: v)));
  }

  /// Reset counter dzikir [key] hari ini. HANYA nolkan counter aktif ini;
  /// total dzikir hari ini (count) TETAP akumulasi sampai reset hari baru.
  static Future<void> resetZikir(String key) async {
    final today = todayStr();
    final zc = _cache.zikirCounter;
    if (zc.date != today) return;
    if ((zc.counts[key] ?? 0) == 0) return;
    final counts = Map<String, int>.from(zc.counts)..remove(key);
    await _save(_cache.copyWith(
      zikirCounter: zc.copyWith(counts: counts),
    ));
  }

  /// Increment zikir +1. No XP awarded (user request 2026-07-02).
  /// Returns (newCount, didLevelUp) — didLevelUp always false now.
  static Future<(int, bool)> incrementZikir({String? key}) async {
    // Auto-claim side quest Dzikir 100x dulu (menyimpan + memuat ulang cache),
    // baru hitung increment di atas state terbaru agar tidak menimpa hasil log.
    final zc0 = _cache.zikirCounter;
    final today0 = todayStr();
    final projected = (zc0.date == today0 ? zc0.count : 0) + 1;
    if (projected >= zikirGoal && !isPrayerCheckedToday('zikir100')) {
      final lvBefore = _cache.level;
      await logPrayerAsync('zikir100', 'side');
      _announceSideQuest('zikir100', _cache.level - lvBefore);
    }
    final today = todayStr();
    final zc = _cache.zikirCounter;
    final newCount = (zc.date == today ? zc.count : 0) + 1;

    // Quest zikir (quest_zikir_33 / quest_zikir_goal) ikut ter-update.
    final quests = _reevaluateQuests(
      _cache.quests,
      _cache.prayerLog,
      _cache.heroStreak,
      _cache.timings,
      newCount,
    );

    final baseCounts =
        zc.date == today ? Map<String, int>.from(zc.counts) : <String, int>{};
    if (key != null) baseCounts[key] = (baseCounts[key] ?? 0) + 1;

    _bumpLife('zikir');
    final newState = _cache.copyWith(
      zikirCounter: ZikirCounter(
        date: today,
        count: newCount,
        counts: baseCounts,
        vibrate: zc.vibrate,
      ),
      quests: quests,
    );
    await _save(newState);
    await refreshBadges();
    // ponytail: no XP, no level-up from zikir — user explicitly removed it
    return (newCount, false);
  }

  // ─── Quran XP (harian, auto-grant, capped — tanpa UI) ───
  // Baca: +1/ayat maju, max 50 ayat (50 XP)/hari.
  // Dengar: tidak ada XP (dihapus atas permintaan user).
  // Anti-farm: maju per-panggilan dibatasi 3 ayat (scroll kilat tidak kredit
  // penuh) dan counter berhenti di cap harian.
  static const quranReadAyahDailyCap = 50;

  // ─── Daily highlight swipe XP ───
  // +1 XP per halaman kartu (Ayat/Hadis/Doa/Kata Ulama) yang pertama dilihat
  // tiap hari. Bitmask anti-farm: tiap halaman cuma bayar sekali per hari.
  // Cap 4/hari.
  static const highlightSwipeXpPerPage = 1;
  // ponytail: 4 = Ayat / Hadis (opsional) / Doa / Kata Ulama. Hadis bisa
  // hilang saat offline, jadi bit-nya bisa tetap 0 — penutup menghitung blok
  // yang benar-benar dirender, bukan konstanta ini.
  static const highlightSwipeMaxPages = 4;

  /// Jumlah bit 1 dalam [mask]. ponytail: Dart tidak punya popcount, dan
  /// bitmask highlight dipakai sebagai ANGKA progres — dicetak mentah jadi
  /// "7 dari 4" setelah 3 blok (0b111 = 7).
  static int bitCount(int mask) {
    var n = 0;
    var m = mask;
    while (m != 0) {
      m &= m - 1;
      n++;
    }
    return n;
  }

  /// Bitmask halaman highlight yang XP-nya sudah diklaim HARI INI.
  /// 0 kalau tanggalnya beda (mask lama diabaikan, bukan direset).
  static int get highlightSwipeClaimedToday {
    final today = todayStr();
    return _cache.highlightSwipeDate == today ? _cache.highlightSwipeMask : 0;
  }

  // ─── XP share kartu (ayat, hadis, asma, doa) ───
  //
  // ponytail: satu-satunya jalur XP share. Dipasang DI DALAM tiap jalur share
  // (bukan di UI), supaya tombol baru tidak bisa diam-diam lupa memberi XP.
  // Anti-farm: cap [shareDailyCap] per hari, pola sama dengan
  // quranReadAyahDailyCap / hadisReadDailyCap. Wajib ber-argumen supaya test
  // bisa menyuntik waktu (deterministik, tanpa jam palsu).
  static const shareXpPerCard = 10;
  static const shareDailyCap = 3; // 30 XP/hari

  /// Jumlah share yang sudah dapat XP hari ini (0..shareDailyCap).
  static int get shareXpCountToday {
    final today = todayStr();
    return _cache.shareXpDate == today ? _cache.shareXpCount : 0;
  }

  /// Beri XP untuk satu share. Return 0 kalau cap harian sudah habis.
  /// Share-nya sendiri TIDAK boleh gagal atau diblokir karena cap.
  static Future<int> awardShareXp([DateTime? now]) async {
    final today = dailyDateKey(now ?? DateTime.now());
    final used = _cache.shareXpDate == today ? _cache.shareXpCount : 0;
    if (used >= shareDailyCap) return 0;
    final newXp = _cache.xp + shareXpPerCard;
    await _save(_cache.copyWith(
      xp: newXp,
      level: getLevelInfo(newXp).level,
      shareXpDate: today,
      shareXpCount: used + 1,
    ));
    return shareXpPerCard;
  }

  static Future<bool> claimHighlightSwipeXp(int page) async {
    if (page < 0 || page >= highlightSwipeMaxPages) return false;
    final today = todayStr();
    var mask =
        _cache.highlightSwipeDate == today ? _cache.highlightSwipeMask : 0;
    final bit = 1 << page;
    if (mask & bit != 0) return false;
    mask |= bit;
    final newXp = _cache.xp + highlightSwipeXpPerPage;
    await _save(_cache.copyWith(
      xp: newXp,
      level: getLevelInfo(newXp).level,
      highlightSwipeDate: today,
      highlightSwipeMask: mask,
    ));
    return true;
  }

  /// Ayat Quran dibaca (maju) hari ini — untuk quest.
  static int get quranAyatToday {
    final s = _cache.quranXp;
    return s.date == todayStr() ? s.readAyatTotal : 0;
  }

  /// Bump counter kumulatif (all-time) untuk badge progresif. Tidak reset harian.
  static void _bumpLife(String key, [int by = 1]) {
    final t = Map<String, int>.from(_cache.lifeTotals);
    t[key] = (t[key] ?? 0) + by;
    _cache = _cache.copyWith(lifeTotals: t);
  }

  static int lifeTotal(String key) => _cache.lifeTotals[key] ?? 0;

  static QuranXpState _qxToday() {
    final s = _cache.quranXp;
    return s.date == todayStr() ? s : QuranXpState(date: todayStr());
  }

  /// Satu-satunya jalur XP baca: dipanggil QuranProgress.save, jadi buka
  /// reader, scroll, dan murattal semuanya tercatat di titik yang sama.
  static Future<void> noteQuranPosition(int surah, int ayah) async {
    var qx = _qxToday();
    if (qx.readAyatTotal >= quranReadAyahDailyCap) return;

    final surahs = await quranData.surahs();
    var global = ayah;
    for (final s in surahs) {
      if (s.number >= surah) break;
      global += s.ayahCount;
    }
    // ponytail: posisi pertama hari ini = 1 ayat; maju dibatasi 3/panggilan.
    final advance = qx.readMaxGlobal == 0
        ? 1
        : (global - qx.readMaxGlobal).clamp(0, 3);
    if (advance <= 0) return;
    qx = qx.copyWith(
      readMaxGlobal: global,
      readAyatTotal: (qx.readAyatTotal + advance)
          .clamp(0, quranReadAyahDailyCap),
    );

    // XP = ayat maju yang belum dibayar, dibatasi cap harian.
    final payable =
        min(quranReadAyahDailyCap - qx.readClaims, qx.readAyatTotal - qx.readClaims);
    final xp = payable * 1;
    final newInfo = getLevelInfo(_cache.xp + xp);
    _bumpLife('quran_ayat', advance);
    await _save(_cache.copyWith(
      xp: _cache.xp + xp,
      level: newInfo.level,
      quranXp: qx.copyWith(readClaims: qx.readClaims + payable),
    ));
    await refreshBadges(); // quran ladder may unlock

    // Auto-claim side quest "Baca Quran" saat target ayat tercapai.
    if (_cache.quranXp.readAyatTotal >= quranSideQuestAyat &&
        !tilawahDoneToday) {
      final lvBefore = _cache.level;
      await logPrayerAsync('tilawah', 'tilawah');
      _announceSideQuest('tilawah', _cache.level - lvBefore);
    }
  }

  // ─── Daily check: streak recovery + comeback counter ───
  // Port dari GameViewModel.runDailyCheckAndRefresh() (main branch Kotlin).
  // Evaluasi hari² yang terlewat antara lastCheckedDate → today.
  // Untuk setiap hari yang missed: pakai freeze jika ada, atau recovery (×0.75) + comebackCount++.
  // Setiap awal minggu (ISO week berbeda), reset freezeAvailable = true untuk semua streak.
  //
  // Mode Haid: skip seluruh evaluasi missed-day — streak tetap sebagaimana adanya,
  // comeback tidak bertambah. Hanya update lastCheckedDate ke hari ini.
  static Future<GameState> runDailyCheck() async {
    final state = _cache;
    final today = todayStr();

    // Already checked today → skip
    if (state.lastCheckedDate == today) {
      if (state.questDate != today) {
        return ensureDailyQuests();
      }
      return state;
    }

    // First-time init
    if (state.lastCheckedDate.isEmpty) {
      final init = state.copyWith(lastCheckedDate: today, questDate: today);
      await _save(init);
      return ensureDailyQuests();
    }

    // ponytail: haid mode — no penalties, just advance the date
    if (state.haidMode) {
      final s = state.copyWith(lastCheckedDate: today);
      await _save(s);
      if (s.questDate != today) return ensureDailyQuests();
      return current;
    }

    final lastChecked = _safeParseDate(state.lastCheckedDate, today);
    final todayDate = _safeParseDate(today, today);

    var hero = state.heroStreak;
    var tilawah = state.tilawahStreak;
    var tracker = Map<String, StreakState>.from(state.perPrayerStreaks);
    // Ensure all 5 wajib keys exist
    for (final p in wajibList) {
      tracker.putIfAbsent(p, () => StreakState());
    }
    var comeback = state.comebackCount;

    // ponytail: streak 'jumat' mingguan — jangan dievaluasi harian (akan
    // tergerus 6 hari berturut sebelum Jumat berikutnya). Weekly streak
    // sudah self-correcting via _updWeeklyStreak (diff==7 → lanjut, else reset).
    tracker.remove('jumat');

    // Week rotation: reset freezeAvailable if different ISO week
    if (_isDifferentWeek(lastChecked, todayDate)) {
      hero = hero.copyWith(freezeAvailable: true);
      tilawah = tilawah.copyWith(freezeAvailable: true);
      for (final k in tracker.keys) {
        tracker[k] = tracker[k]!.copyWith(freezeAvailable: true);
      }
    }

    // Evaluate missed days: lastChecked+1 .. today-1 (exclusive of today)
    var shields = state.freezeShields;
    final savedDates = List<String>.from(state.freezeSavedDates);
    // A1: gap = jumlah hari missed. Gap 3+ hari → nanti dapat welcome-back shield.
    final missedDays = todayDate.difference(lastChecked).inDays - 1;
    var evalDate = lastChecked.add(const Duration(days: 1));
    while (evalDate.isBefore(todayDate)) {
      final evalStr = _dateKey(evalDate);

      // Freeze shield: jika ADA streak yang masih aktif (current>0) dan hari
      // itu tidak lengkap (wajib ATAU tilawah miss) → konsumsi 1 shield,
      // lewati penalty SEMUA streak hari itu + catat tanggal proteksi
      // (riwayat "diselamatkan"). (1 shield = 1 hari aman.)
      final wajibOk = _allWajibLoggedForDate(state, evalStr);
      final tilawahOk = _prayerLoggedForDate(state, evalStr, 'tilawah');
      var needsShield = false;
      if (shields > 0) {
        final anyActiveStreak = hero.current > 0 ||
            tilawah.current > 0 ||
            tracker.values.any((s) => s.current > 0);
        needsShield = anyActiveStreak && (!wajibOk || !tilawahOk);
      }
      if (needsShield) {
        shields -= 1;
        savedDates.add(evalStr);
        // Seluruh hari itu dilindungi: majukan tanggal semua streak yang masih
        // hidup, sama seperti kalau hari itu benar-benar dikerjakan.
        hero = _markDateSaved(hero, evalStr);
        tilawah = _markDateSaved(tilawah, evalStr);
        for (final p in tracker.keys) {
          tracker[p] = _markDateSaved(tracker[p]!, evalStr);
        }
      }

      if (!needsShield) {
        hero = _evalStreakMissed(
          hero,
          _allWajibLoggedForDate(state, evalStr),
          evalStr,
        );
        tilawah = _evalStreakMissed(
          tilawah,
          _prayerLoggedForDate(state, evalStr, 'tilawah'),
          evalStr,
        );
        for (final p in tracker.keys) {
          tracker[p] = _evalStreakMissed(
            tracker[p]!,
            _prayerLoggedForDate(state, evalStr, p),
            evalStr,
          );
        }
      }
      evalDate = evalDate.add(const Duration(days: 1));
    }

    // Count recoveries (compare before/after)
    final heroRecoveries = _countRecovery(state.heroStreak, hero);
    final tilawahRecoveries = _countRecovery(state.tilawahStreak, tilawah);
    var prayerRecoveries = 0;
    for (final k in tracker.keys) {
      prayerRecoveries += _countRecovery(
        state.perPrayerStreaks[k] ?? StreakState(),
        tracker[k]!,
      );
    }
    comeback += heroRecoveries + tilawahRecoveries + prayerRecoveries;

    // A1: welcome-back shield — gap 3+ hari → user balik dapat 1 shield
    // gratis (safety net "never miss twice"). Cap inventory 3 (kelebihan ke XP).
    var finalShields = shields;
    var finalXp = state.xp;
    if (missedDays >= 3) {
      if (finalShields < 3) {
        finalShields += 1;
      } else {
        finalXp += 30; // cap penuh → konversi ke XP
      }
    }

    final updated = state.copyWith(
      xp: finalXp,
      heroStreak: hero,
      perPrayerStreaks: tracker,
      tilawahStreak: tilawah,
      comebackCount: comeback,
      freezeShields: finalShields,
      freezeSavedDates: savedDates,
      lastCheckedDate: today,
    );
    await _save(updated);
    await refreshBadges(); // comeback_king may unlock

    // Generate fresh quests for today if needed
    if (updated.questDate != today) {
      return ensureDailyQuests();
    }
    return current;
  }

  /// Apply missed-day penalty to a single streak.
  /// If [logged] is true, no penalty. If freezeAvailable, consume freeze.
  /// Else recovery: current × 0.75 (min 1 if was >0), mark comeback.
  static StreakState _evalStreakMissed(
    StreakState s,
    bool logged,
    String evalDate,
  ) {
    if (logged || s.lastDate == evalDate) return s;
    // A3: streak sudah 0 → tidak ada yang dilindungi, jangan buang freeze.
    if (s.current == 0) return s;
    if (s.freezeAvailable) {
      return s.copyWith(freezeAvailable: false, lastDate: evalDate);
    }
    if (s.current > 0) {
      final recovered = (s.current * 0.75).floor().clamp(1, s.current);
      // Bug fix: tulis lastDate di recovery branch juga, supaya _updStreak
      // besok tidak salah-increment (lama: chain stale sampai user re-log).
      return s.copyWith(current: recovered, lastDate: evalDate);
    }
    return s;
  }

  /// HARI YANG DILINDUNGI SHIELD: streak-nya dilanjutkan, jadi tanggalnya
  /// harus tetap dianggap "hari terakhir streak" untuk evaluasi hari
  /// berikutnya.
  ///
  /// Tanpa ini, hari yang diselamatkan tidak pernah melewati `_updStreak`
  /// sehingga `lastDate` tertinggal di belakang. Log berikutnya lalu melihat
  /// "kemarin" != lastDate dan mereset streak ke 1, padahal rantainya tidak
  /// pernah putus. Gejala di layar: sudah sholat kemarin, angka di tab Profil
  /// tetap 1.
  ///
  /// Aturannya sama dengan evaluasi hari biasa: hanya maju kalau tanggalnya
  /// lebih baru, supaya `lastDate` tidak pernah mundur.
  static StreakState _markDateSaved(StreakState s, String savedDate) {
    if (s.lastDate.compareTo(savedDate) >= 0) return s;
    return s.copyWith(lastDate: savedDate);
  }

  static int _countRecovery(StreakState before, StreakState after) {
    // Recovery = current decreased without freeze consumption
    if (after.current < before.current &&
        after.freezeAvailable == before.freezeAvailable) {
      return 1;
    }
    return 0;
  }

  static bool _allWajibLoggedForDate(GameState state, String date) {
    return wajibList.every(
      (p) => state.prayerLog.any((l) => l.date == date && l.prayer == p),
    );
  }

  static bool _prayerLoggedForDate(
    GameState state,
    String date,
    String prayer,
  ) {
    return state.prayerLog.any((l) => l.date == date && l.prayer == prayer);
  }

  static String _dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Parse YYYY-MM-DD; kalau gagal (corrupted save) fallback ke todayKey
  /// supaya daily refresh tidak crash dan streak di-evaluate ulang.
  static DateTime _safeParseDate(String s, String todayKey) {
    try {
      return DateTime.parse(s);
    } catch (_) {
      return DateTime.parse(todayKey);
    }
  }

  /// Check if two dates are in different ISO weeks.
  /// ISO week: Monday = start of week. Week 1 = first week with Thursday.
  static bool _isDifferentWeek(DateTime a, DateTime b) {
    // Find Monday of each date's week
    final aMonday = a.subtract(Duration(days: a.weekday - 1));
    final bMonday = b.subtract(Duration(days: b.weekday - 1));
    return aMonday != bMonday;
  }

  static Future<GameState> ensureDailyQuests() async {
    if (_cache.questDate == todayStr() && _cache.quests.isNotEmpty) {
      return _cache;
    }
    final quests = generateQuestPool();
    final newState = _cache.copyWith(quests: quests, questDate: todayStr());
    await _save(newState);
    return newState;
  }

  // ─── Derived getters ───
  static const wajibList = ['subuh', 'dzuhur', 'ashar', 'maghrib', 'isya'];

  /// Satu-satunya sumber jenis sholat sunnah yang dilacak app.
  /// ponytail: daftar baris Bonus Quest (home_tab `_sunnahQuests`) dan
  /// denominator ring "SUNNAH" membaca panjang list ini — dulu keduanya
  /// konstanta terpisah (`/8`) yang bisa drift diam-diam tanpa tes gagal.
  /// Tambah jenis sunnah di sini + case `isSunnahOnTime`/`sunnahHint`-nya;
  /// tes `sunnah_home_ring_test` menahan keduanya tetap sinkron.
  static const sunnahKeys = [
    'dhuha',
    'tahajjud',
    'rawatib_subuh_qobliyah',
    'rawatib_dzuhur_qobliyah',
    'rawatib_dzuhur_ba_diyyah',
    'rawatib_ashar_qobliyah',
    'rawatib_maghrib_ba_diyyah',
    'rawatib_isya_ba_diyyah',
  ];

  static int get checkedWajibToday => wajibList
      .where(
        (p) =>
            _cache.prayerLog.any((l) => l.date == todayStr() && l.prayer == p),
      )
      .length;

  static int get sunnahCountToday => _cache.prayerLog
      .where(
        (l) => l.date == todayStr() && sunnahKeys.contains(l.prayer),
      )
      .length;

  static bool get tilawahDoneToday => _cache.prayerLog.any(
    (l) => l.date == todayStr() && l.prayer == 'tilawah',
  );

  static bool isPrayerCheckedToday(String prayer) =>
      _cache.prayerLog.any((l) => l.date == todayStr() && l.prayer == prayer);

  /// Sholat wajib berikutnya + countdown-nya.
  ///
  /// Dulu mengembalikan string pipe (`'Subuh|04:42|1j 20m lagi'`) yang dipecah
  /// pemanggil — countdown-nya literal Indonesia dan tak bisa ikut bahasa.
  /// Sekarang record, dan teksnya dari ARB (key `jdCountdown*` yang sudah
  /// dipakai tab Jadwal, jadi Home & Jadwal tidak bisa lagi beda bahasa).
  static ({String name, String time, String countdown}) nextPrayerInfo(
    Timings t,
    AppL10n l10n,
  ) {
    final now = nowHHmm();
    final list = [
      (l10n.prayerSubuh, t.subuh),
      (l10n.prayerDzuhur, t.dzuhur),
      (l10n.prayerAshar, t.ashar),
      (l10n.prayerMaghrib, t.maghrib),
      (l10n.prayerIsya, t.isya),
    ];
    for (final (n, time) in list) {
      if (isAfter(time, now)) {
        final diff = minDiff(time, now);
        final h = diff ~/ 60, m = diff % 60;
        return (
          name: n,
          time: time,
          countdown: h > 0 ? l10n.jdCountdownHm(h, m) : l10n.jdCountdownM(m),
        );
      }
    }
    return (
      name: l10n.prayerSubuh,
      time: t.subuh,
      countdown: l10n.jdCountdownTomorrow,
    );
  }

  // ─── Daily Reward Chest ───
  // Port dari GameViewModel.kt claimDailyChest() (main branch Kotlin).
  // Syarat: 5/5 wajib selesai hari ini + belum dibuka hari ini.
  // Reward: 10% cosmetic free baru, 90% +30 XP.

  static const chestRewardPool = <(String name, String emoji)>[
    ('Lencana Bulan Sabit Menyala', '🌙'),
    ('Efek Aura Sultan', '🔱'),
    ('Bingkai Penjelajah Subuh', '🖼️'),
    ('Gelar Pembasmi Sunyi Tahajjud', '⚔️'),
    ('Ikon Ramuan Mana Dzikir', '🧪'),
    ('Segel Penjaga Maghrib', '🌌'),
    ('Jejak Api Istiqomah', '☄️'),
    ("Jubah Bijak Al-Qur'an", '🥋'),
    ('Sayap Malaikat Istiqomah', '👼'),
    ('Pedang Sholat Mitik', '🗡️'),
  ];

  /// Jumlah wajib yang sudah dicatat hari ini (0..5).
  static int get todayWajibCount => wajibList
      .where(
        (p) =>
            _cache.prayerLog.any((l) => l.date == todayStr() && l.prayer == p),
      )
      .length;

  /// True jika 3+/5 wajib logged hari ini + chest belum dibuka hari ini.
  /// A2: buka jalur recovery — 3-4/5 = mini chest (reward kecil),
  /// 5/5 = full chest (shield + cosmetic + XP penuh).
  static bool get isDailyChestAvailable {
    if (_cache.dailyChestOpenedDate == todayStr()) return false;
    return todayWajibCount >= 3;
  }

  /// True jika chest hari ini = full (5/5). Mini jika 3-4/5.
  static bool get isDailyChestFull => todayWajibCount >= 5;

  /// True if chest already opened today.
  static bool get isDailyChestOpened =>
      _cache.dailyChestOpenedDate == todayStr();

  /// Claim the daily chest. Returns reveal data or null if not eligible.
  /// Full (5/5): 15% freeze shield, 10% cosmetic, 75% +30 XP.
  /// Mini (3-4/5): +15 XP saja (tanpa shield/cosmetic) — jalur recovery.
  static Future<ChestRevealState?> claimDailyChest() async {
    if (!isDailyChestAvailable) return null;

    // Mini chest: reward kecil, langsung claim.
    if (!isDailyChestFull) {
      final oldInfo = getLevelInfo(_cache.xp);
      final newInfo = getLevelInfo(_cache.xp + 15);
      await _save(_cache.copyWith(
        xp: _cache.xp + 15,
        level: newInfo.level,
        dailyChestOpenedDate: todayStr(),
      ));
      return ChestRevealState(
        xpReward: 15,
        rewardName: '15 XP',
        rewardEmoji: '✨',
        cosmeticId: null,
        levelsGained: newInfo.level - oldInfo.level,
        done: todayWajibCount,
      );
    }

    final roll = debugChestRoll ?? _rng.nextInt(100);
    // Freeze shield (15%) — item tersimpan, auto-pakai saat missed day.
    if (roll < 15) {
      final newShields = _cache.freezeShields + 1;
      await _save(_cache.copyWith(
        freezeShields: newShields,
        dailyChestOpenedDate: todayStr(),
      ));
      return ChestRevealState(
        xpReward: 0,
        rewardName: 'Freeze Shield',
        rewardEmoji: '❄️',
        cosmeticId: null,
        levelsGained: 0,
        isShield: true,
        shieldCount: newShields,
        done: todayWajibCount,
      );
    }

    final unlockCosmetic = roll < 25; // 10% dari 100 (setelah 15% shield)
    final unownedFree = CosmeticCatalog.all
        .where(
          (c) =>
              c.access == CosmeticAccess.free &&
              !CosmeticCatalog.isDefault(c.id) &&
              !_cache.ownedCosmetics.contains(c.id),
        )
        .toList();
    final cosmetic = unlockCosmetic && unownedFree.isNotEmpty
        ? unownedFree[(debugChestPickIndex ??
                  _rng.nextInt(unownedFree.length)) %
              unownedFree.length]
        : null;
    final xpReward = cosmetic == null ? 30 : 0;
    final oldInfo = getLevelInfo(_cache.xp);
    final newInfo = getLevelInfo(_cache.xp + xpReward);

    await _save(
      _cache.copyWith(
        xp: _cache.xp + xpReward,
        level: newInfo.level,
        ownedCosmetics: cosmetic == null
            ? _cache.ownedCosmetics
            : [..._cache.ownedCosmetics, cosmetic.id],
        dailyChestOpenedDate: todayStr(),
      ),
    );
    await refreshBadges(); // mythic_reached may unlock

    return ChestRevealState(
      xpReward: xpReward,
      rewardName: cosmetic?.name ?? '30 XP',
      rewardEmoji: cosmetic?.emoji ?? '✨',
      cosmeticId: cosmetic?.id,
      levelsGained: newInfo.level - oldInfo.level,
      done: todayWajibCount,
    );
  }
}

/// Chest reveal data returned by [GameService.claimDailyChest].
class ChestRevealState {
  final int xpReward;
  final String rewardName;
  final String rewardEmoji;
  final String? cosmeticId;
  final int levelsGained;
  final bool isShield; // true jika reward = freeze shield
  final int shieldCount; // total freeze shields setelah claim

  /// Jumlah sholat wajib yang tercatat saat chest dibuka (3..5). Dipakai
  /// judul mini chest ("Alhamdulillah, {done} Wajib"); chest penuh abaikan.
  final int done;

  bool get isCosmetic => cosmeticId != null;
  bool get isDuplicate => false;
  const ChestRevealState({
    required this.xpReward,
    required this.rewardName,
    required this.rewardEmoji,
    this.cosmeticId,
    required this.levelsGained,
    this.isShield = false,
    this.shieldCount = 0,
    this.done = 5,
  });
}

// ponytail: self-check
void main() {
  // Level curve sanity
  assert(
    GameService.xpNeededForLevel(1) == 48 ||
        GameService.xpNeededForLevel(1) == 49,
  );
  final info = GameService.getLevelInfo(0);
  assert(info.level == 1 && info.progress == 0);
  final info2 = GameService.getLevelInfo(1000);
  assert(info2.level >= 5);
  // ignore: avoid_print
  print('GameService OK: level 0→${info.level}, 1000xp→${info2.level}');
}
