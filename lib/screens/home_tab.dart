import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/home_sky.dart';
import '../../widgets/home_stage.dart';
import '../../widgets/tier_avatar.dart';
import '../../services/game_service.dart';
import '../../services/sky_phase.dart';
import '../../services/widget_link.dart';
import '../../services/prayer_service.dart';
import '../../services/notification_service.dart';
import '../../services/achievement_service.dart';
import '../../widgets/xp_toast.dart';
import '../../widgets/chest_announcer.dart';
import 'naik_level_screen.dart';
import 'quest_claim_screen.dart';
import 'dzikir_screen.dart';
import 'hadis_screen.dart';
import 'asma_screen.dart';
import 'doa_screen.dart';
import 'qibla_screen.dart';
import 'daily_highlight_screen.dart';
import 'hari_penting_screen.dart';
import 'ayat_situasi_screen.dart';
import '../theme/app_icons.dart';
import '../l10n/app_localizations.dart';

/// Baris Bonus Quest Sunnah — urut waktu ibadah.
/// ponytail: SATU daftar dipakai dua tempat (list di `_BonusQuest` dan
/// hitungan di judulnya). Panjangnya wajib == `GameService.sunnahKeys`.
/// ponytail: teks (nama + keterangan) tidak lagi di tabel — diambil dari ARB
/// lewat [_sunnahText]. Tabel ini hanya memegang kunci + ikon.
const _sunnahQuests = <(String, IconData)>[
  ('dhuha', AppIcons.wbSunny),
  ('tahajjud', AppIcons.nightsStay),
  ('rawatib_subuh_qobliyah', AppIcons.history),
  ('rawatib_dzuhur_qobliyah', AppIcons.history),
  ('rawatib_dzuhur_ba_diyyah', AppIcons.history),
  ('rawatib_ashar_qobliyah', AppIcons.history),
  ('rawatib_maghrib_ba_diyyah', AppIcons.history),
  ('rawatib_isya_ba_diyyah', AppIcons.history),
];

/// Nama + keterangan satu baris Bonus Quest, dalam bahasa aktif.
/// Kunci tak dikenal jatuh ke kunci mentah (bukan crash) — isi switch ini dan
/// tabel di atas wajib sama, dikunci `sunnah_home_ring_test`.
(String, String) _sunnahText(String key, AppL10n l10n) => switch (key) {
  'dhuha' => (l10n.sunnahDhuhaName, l10n.sunnahDhuhaDesc),
  'tahajjud' => (l10n.sunnahTahajjudName, l10n.sunnahTahajjudDesc),
  'rawatib_subuh_qobliyah' => (
    l10n.sunnahQobliyahSubuhName,
    l10n.sunnahQobliyahSubuhDesc,
  ),
  'rawatib_dzuhur_qobliyah' => (
    l10n.sunnahQobliyahDzuhurName,
    l10n.sunnahQobliyahDzuhurDesc,
  ),
  'rawatib_dzuhur_ba_diyyah' => (
    l10n.sunnahBadiyahDzuhurName,
    l10n.sunnahBadiyahDzuhurDesc,
  ),
  'rawatib_ashar_qobliyah' => (
    l10n.sunnahQobliyahAsharName,
    l10n.sunnahQobliyahAsharDesc,
  ),
  'rawatib_maghrib_ba_diyyah' => (
    l10n.sunnahBadiyahMaghribName,
    l10n.sunnahBadiyahMaghribDesc,
  ),
  'rawatib_isya_ba_diyyah' => (
    l10n.sunnahBadiyahIsyaName,
    l10n.sunnahBadiyahIsyaDesc,
  ),
  _ => (key, ''),
};

/// Home / Dashboard Utama — live game logic (port V3), design preserved.
class HomeTab extends StatefulWidget {
  const HomeTab({super.key});

  /// Kunci sunnah yang benar-benar dirender baris Bonus Quest. Dipakai tes
  /// untuk mengunci kesamaan dengan GameService.sunnahKeys + ring denominator.
  @visibleForTesting
  static List<String> get bonusSunnahKeys =>
      [for (final q in _sunnahQuests) q.$1];
  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  GameState _state = GameState();
  String _nickname = '';
  String _claimingQuestId = '';
  String _error = '';

  /// Kunci daftar quest: dipakai untuk menggulir ke sana saat app dibuka dari
  /// tap widget (deep link `...://quests`).
  final GlobalKey _questSectionKey = GlobalKey();
  final ScrollController _scrollCtl = ScrollController();

  /// Tinggi panggung berubah (tombol hilang setelah sholat dicatat); garis
  /// tanah siluet masjid mengikutinya supaya selalu di belakang titik sholat.
  final GlobalKey _stageKey = GlobalKey();
  final ValueNotifier<double?> _stageHeight = ValueNotifier(null);

  void _measureStage() =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final box = _stageKey.currentContext?.findRenderObject();
        if (mounted && box is RenderBox && box.hasSize) {
          _stageHeight.value = box.size.height;
        }
      });

  @override
  void initState() {
    super.initState();
    // ponytail: load in background; never block the first paint
    _load(showLoading: false);
    // Rebuild when game state changes (prayer log, quests, XP) from other tabs.
    GameService.stateVersion.addListener(_onStateChanged);
    // Kota diganti dari tab jadwal/profil → refetch timing kota baru
    // (sekalian reschedule notif adzan di _fetchTimingsSilently).
    PrayerService.locationVersion.addListener(_onLocationChanged);
    // Widget home screen: tap = minta gulir ke daftar quest. Bukan claim.
    WidgetLink.requestCount.addListener(_onWidgetRequest);
    // Sinyal mungkin sudah tiba sebelum layar ini hidup (app dibuka dari
    // widget). Nilai kounter tidak hilang, jadi cukup periksa sekali di sini.
    WidgetsBinding.instance.addPostFrameCallback((_) => _onWidgetRequest());
  }

  /// Gulir ke daftar quest kalau widget memintanya, lalu habiskan sinyalnya.
  ///
  /// Dua fase, karena satu fase tidak cukup: `ListView` membuang anak yang
  /// belum pernah terlihat, jadi key section quest belum punya context persis
  /// saat diminta. Fase 1 melompat ke dasar supaya seluruh daftar dibangun;
  /// fase 2 melompat tepat ke section quest. Keduanya `jumpTo`, bukan animasi:
  /// tap widget adalah navigasi ("buka di quest"), bukan pertunjukan gulir.
  void _onWidgetRequest() {
    if (WidgetLink.pending == 0) return;
    unawaited(_scrollToQuests());
  }

  Future<void> _scrollToQuests() async {
    if (!mounted || !_scrollCtl.hasClients) return;
    WidgetLink.consume();

    // Selalu lompat ke dasar dulu: section quest ada di bawah dan ListView
    // belum membangunnya, jadi context-nya null kalau tidak dipaksa.
    _scrollCtl.jumpTo(_scrollCtl.position.maxScrollExtent);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;

    final ctx = _questSectionKey.currentContext;
    final ro = ctx?.findRenderObject();
    if (ro == null) return; // sudah di dasar; daftar quest terlihat
    final viewport = RenderAbstractViewport.maybeOf(ro);
    if (viewport == null) return;
    final target = viewport
        .getOffsetToReveal(ro, 0.1)
        .offset
        .clamp(0.0, _scrollCtl.position.maxScrollExtent);
    _scrollCtl.jumpTo(target);
  }

  @override
  void dispose() {
    GameService.stateVersion.removeListener(_onStateChanged);
    PrayerService.locationVersion.removeListener(_onLocationChanged);
    WidgetLink.requestCount.removeListener(_onWidgetRequest);
    _scrollCtl.dispose();
    _stageHeight.dispose();
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) setState(() => _state = GameService.current);
  }

  Future<void> _onLocationChanged() async {
    await _fetchTimingsSilently();
    if (mounted) setState(() => _state = GameService.current);
  }

  Future<void> _load({bool showLoading = true}) async {
    _error = '';
    try {
      // Sequential game mutations first — runDailyCheck / ensureDailyQuests
      // write GameService.current; achievements need the post-mutation snapshot.
      await GameService.load();
      await GameService.runDailyCheck();
      await GameService.ensureDailyQuests();
      // 15: "Shield aktif kemarin" — momen relief. Banner sekali per hari.
      if (mounted) _maybeShowShieldSaved();
      // Independent I/O after state is settled.
      late SharedPreferences p;
      await Future.wait([
        // Backfill diam-diam: progress lama (mis. streak sebelum update app)
        // langsung terisi tanpa memberondong popup saat buka.
        AchievementService.refresh(silent: true),
        _fetchTimingsSilently(),
        SharedPreferences.getInstance().then((v) => p = v),
      ]);
      if (mounted) {
        setState(() {
          _state = GameService.current;
          _nickname = p.getString('nickname') ?? '';
        });
      }
    } catch (e, st) {
      // ignore: avoid_print
      print('HOME_LOAD_ERROR: $e\n$st');
      if (mounted) setState(() => _error = e.toString());
    } finally {
      // ponytail: no loading flag to reset
    }
  }

  Future<void> _fetchTimingsSilently() async {
    try {
      final loc = await PrayerService.loadLocation();
      if (loc == null) return;
      final j = await PrayerService.fetchSchedule(
        cityId: loc.id,
        cityName: loc.name,
      ).timeout(const Duration(seconds: 5), onTimeout: () => null);
      if (j != null) {
        await GameService.setTimings(
          Timings(
            imsak: j['imsak'] ?? '04:30',
            subuh: j['subuh'] ?? '04:42',
            terbit: j['terbit'] ?? '05:55',
            dhuha: j['dhuha'] ?? '06:20',
            dzuhur: j['dzuhur'] ?? '12:01',
            ashar: j['ashar'] ?? '15:20',
            maghrib: j['maghrib'] ?? '17:55',
            isya: j['isya'] ?? '19:08',
          ),
        );
        // Schedule adhan reminders if enabled
        if (await NotificationService.isRemindersEnabled()) {
          await NotificationService.scheduleAdhanReminders(loc.name, {
            'imsak': j['imsak'] ?? '04:30',
            'subuh': j['subuh'] ?? '04:42',
            'terbit': j['terbit'] ?? '05:55',
            'dzuhur': j['dzuhur'] ?? '12:01',
            'ashar': j['ashar'] ?? '15:20',
            'maghrib': j['maghrib'] ?? '17:55',
            'isya': j['isya'] ?? '19:08',
          });
        }
      }
    } catch (_) {
      // ponytail: timings are optional; never let this block home
    }
  }

  /// Ketukan titik sholat. Menghapus catatan minta konfirmasi dulu: titiknya
  /// kecil dan penghapusan mengurangi XP.
  Future<void> _onPrayerDot(String prayer) async {
    if (GameService.isPrayerCheckedToday(prayer)) {
      final l10n = AppL10n.of(context);
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.homeUnlogTitle(wajibLabel(prayer, l10n))),
          content: Text(l10n.homeUnlogBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.commonCancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.homeUnlogConfirm),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    await _togglePrayer(prayer, 'wajib');
  }

  Future<void> _togglePrayer(String prayer, String type) async {
    // Di luar window (mis. Subuh lewat 3 jam dari adzan) status beku —
    // tidak bisa dicentang ataupun dibatalkan lagi.
    if (type == 'wajib' &&
        !GameService.isPrayerWindowOpen(prayer, _state.timings)) {
      _toast(
        '🔒 ${GameService.wajibLockHint(prayer, _state.timings, AppL10n.of(context))}',
      );
      return;
    }
    final isLogged = GameService.isPrayerCheckedToday(prayer);
    if (isLogged) {
      final s = await GameService.unlogPrayer(prayer);
      if (!mounted) return;
      setState(() => _state = s);
      return;
    }
    if (type == 'sunnah' &&
        !GameService.isSunnahOnTime(prayer, _state.timings)) {
      // Catch-up (2026-10-02): sunnah telat bisa di-claim dari baris EXPANDED —
      // reward XP lebih kecil (10 bukan 15) karena on-time tetap lebih baik.
      // Collapsed list TETAP menyembunyikan yang telat; ini jalur dari expanded.
      var ok = false;
      try {
        final res = await GameService.logPrayerAsync(prayer, type,
            catchUp: true);
        if (res != null) {
          ok = true;
          if (!mounted) return;
          setState(() => _state = res.$1);
          showXpToast(context, res.$2);
        }
      } catch (_) {}
      if (!ok && mounted) {
        _toast('⏰ ${GameService.sunnahHint(prayer, AppL10n.of(context))}');
      }
      return;
    }
    var bonusXp = 0;
    if (type == 'wajib') {
      final chosen = await _askWajibBonus(prayer);
      if (chosen == null) return; // sheet ditutup — batalkan claim
      bonusXp = chosen;
    }
    final res = await GameService.logPrayerAsync(prayer, type, bonusXp: bonusXp);
    if (!mounted) return;
    if (res == null) {
      _toast(AppL10n.of(context).homeLogDuplicate);
      return;
    }
    setState(() => _state = res.$1);
    final (_, xp, levelsGained) = res;
    showXpToast(context, xp);
    // Medali baru → antrean announcer global (overlay DashboardShell).
    await AchievementService.refresh();
    if (levelsGained > 0 && mounted) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => NaikLevelScreen(
              xpGained: xp,
              levelsGained: levelsGained,
              source: AppL10n.of(
                context,
              ).homeLevelUpSource(wajibLabel(prayer, AppL10n.of(context)))),
        ),
      );
    }
  }

  /// Bottom sheet: pilih bonus XP saat claim sholat wajib.
  /// Returns bonus XP (0/15/30) atau null kalau sheet ditutup tanpa pilih.
  Future<int?> _askWajibBonus(String prayer) {
    final l10n = AppL10n.of(context);
    return showModalBottomSheet<int>(
      context: context,
      backgroundColor: AppColors.surfaceContainerHigh,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.homeAskWajibTitle(wajibLabel(prayer, l10n)),
                style: AppText.titleLg().copyWith(color: AppColors.onSurface),
              ),
              const SizedBox(height: 2),
              Text(
                l10n.homeAskWajibBody,
                style: AppText.bodyMd().copyWith(
                  color: AppColors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              _bonusTile(
                ctx,
                icon: AppIcons.schedule,
                title: l10n.homeBonusOnTime,
                subtitle: l10n.homeBonusOnTimeSub,
                xpLabel: '+15 XP',
                accent: AppColors.primary,
                onTap: () => Navigator.pop(ctx, GameService.timelyBonusXp),
              ),
              _bonusTile(
                ctx,
                icon: AppIcons.mosque,
                title: l10n.homeBonusJamaah,
                subtitle: l10n.homeBonusJamaahSub,
                xpLabel: '+30 XP',
                accent: AppColors.secondaryContainer,
                onTap: () => Navigator.pop(ctx, GameService.jamaahBonusXp),
              ),
              _bonusTile(
                ctx,
                icon: AppIcons.check,
                title: l10n.homeBonusPlain,
                subtitle: l10n.homeBonusPlainSub,
                xpLabel: '+0',
                accent: AppColors.onSurfaceVariant,
                onTap: () => Navigator.pop(ctx, 0),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bonusTile(
    BuildContext ctx, {
    required IconData icon,
    required String title,
    required String subtitle,
    required String xpLabel,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Material(
        color: AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              children: [
                Icon(icon, color: accent, size: 22),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: AppText.bodyLg().copyWith(
                          color: AppColors.onSurface,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: AppText.bodyMd().copyWith(
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(xpLabel, style: AppText.labelCaps().copyWith(color: accent)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _claimQuest(Quest q) async {
    if (!q.completed || q.claimed || _claimingQuestId.isNotEmpty) return;
    setState(() => _claimingQuestId = q.id);
    final (s, levelsGained) = await GameService.claimQuest(q.id);
    if (!mounted) return;
    setState(() {
      _state = s;
      _claimingQuestId = '';
    });
    showXpToast(context, q.xpReward);
    // XP quest bisa memicu medali rank (WARRIOR..MYTHIC).
    await AchievementService.refresh();
    // Quest harian claim event: kalau level-up, NaikLevelScreen menang
    // (register riang + confetti, sudah jadi expected user feedback).
    // Kalau tidak, tampilkan QuestClaimScreen — layar singkat hangat
    // yang affirmative ("Alhamdulillah", quote islami, dorongan).
    // NaikLevelScreen lama masih jalan untuk events yang naik rank.
    if (levelsGained > 0 && mounted) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => NaikLevelScreen(
              xpGained: q.xpReward,
              levelsGained: levelsGained,
              source: q.localizedDesc(AppL10n.of(context))),
        ),
      );
    } else if (mounted) {
      final claimed = _state.quests.where((x) => x.claimed).length;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => QuestClaimScreen(
            quest: q,
            xpGained: q.xpReward,
            claimedTodayCount: claimed,
            isHaidMode: _state.haidMode,
          ),
        ),
      );
    }
  }

  void _toast(String msg, {bool top = false}) {
    final screenHeight = MediaQuery.of(context).size.height;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          msg,
          style: AppText.bodyMd().copyWith(color: AppColors.onSurface),
        ),
        backgroundColor: AppColors.surfaceContainerLowest,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        margin: top ? EdgeInsets.only(bottom: screenHeight - 80) : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = GameService.getLevelInfo(_state.xp);
    _measureStage();
    return Container(
      color: Colors.transparent,
      child: SafeArea(
        bottom: false,
        child: _withSkyline(RefreshIndicator(
          color: AppColors.primary,
          onRefresh: () => _load(showLoading: true),
          child: ListView(
            controller: _scrollCtl,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: 100),
            children: [
              _section(
                NotificationListener<SizeChangedLayoutNotification>(
                  onNotification: (_) {
                    _measureStage();
                    return true;
                  },
                  child: SizeChangedLayoutNotifier(
                    child: HomeStage(
                      key: _stageKey,
                      state: _state,
                      nickname: _nickname,
                      onPrayerTap: _onPrayerDot,
                      onOpenChest: _claimChest,
                    ),
                  ),
                ),
              ),
              if (_error.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                _section(
                  ErrorRetry(
                    message: AppL10n.of(context).homeLoadFailed,
                    onRetry: _load,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              _section(_heroRank(info)),
              const SizedBox(height: AppSpacing.sm),
              _section(_dailyChest()),
              const SizedBox(height: AppSpacing.lg),
              _section(_quickActions()),
              const SizedBox(height: AppSpacing.lg),
              if (_state.quests.isNotEmpty) ...[
                KeyedSubtree(
                  key: _questSectionKey,
                  child: _section(_questList()),
                ),
                const SizedBox(height: AppSpacing.lg),
              ],
              _section(
                _BonusQuest(
                  state: _state,
                  onToggle: (id) => _togglePrayer(id, 'sunnah'),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              _section(_sideQuest(context)),
            ],
          ),
        )),
      ),
    );
  }

  /// Siluet diam di belakang daftar; isi Home bergulir di atasnya.
  Widget _withSkyline(Widget child) {
    // shortcut: fase dibaca saat Home dibangun ulang, jadi lampu jendela bisa
    // telat menyala kalau layar dibiarkan terbuka melewati Maghrib.
    final phase = skyPhaseAt(_state.timings, GameService.nowHHmm());
    return Stack(
      fit: StackFit.expand,
      children: [
        // Anak pertama selalu ada, juga di tema terang: kalau urutannya
        // berubah, ganti tema mengulang posisi gulir daftar.
        RepaintBoundary(
          child: ValueListenableBuilder(
            valueListenable: _stageHeight,
            builder: (_, height, _) => height == null || isLightTheme
                ? const SizedBox.expand()
                : MosqueSkyline(
                    ground: AppSpacing.lg + height + 14,
                    lit: const {
                      SkyPhase.subuh,
                      SkyPhase.maghrib,
                      SkyPhase.isya,
                    }.contains(phase),
                  ),
          ),
        ),
        child,
      ],
    );
  }

  /// Margin layar kiri-kanan.
  Widget _section(Widget child) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: child,
    );
  }

  // ── HUD chrome budget ─────────────────────────────────────────────
  // Redesign minimalis: glow & border HANYA di (1) tombol panggung dan kartu
  // level, (2) baris "aktif sekarang", (3) shimmer claimable.
  // Kartu tenang pakai FlatCard, header pakai HudHeader (common.dart).
  //
  // ponytail: baris header (logo 22px + "MUSLIM LEVELING" + gear) DIHAPUS
  // 2026-09-26. Tiga alasan yang bertahan: (1) identitas app muncul 3x di satu
  // layar — logo, teks appTitle, dan appTitle lagi sebagai pengganti nama user
  // yang kosong di baris metadata hero; (2) `appTitle` = "Muslim Leveling" di
  // KEEMPAT locale, jadi nol informasi di dalam app — label di bawah ikon
  // launcher sudah menuliskan itu; (3) hero sudah punya anchor sendiri:
  // _RankMedallion yang warnanya berubah tiap naik tier. Gear-nya juga dihapus
  // karena kerjanya hanya pindah ke tab Profil yang sudah ada di nav bawah.
  // Referensi appllama (nav-headers): STEEZY/HuntStand/Brainpal semua memilih
  // SATU anchor di baris atas, bukan dua.

  Widget _heroRank(LevelInfo info) {
    final l10n = AppL10n.of(context);
    final tier = getTierVisualConfig(getTierName(info.level));
    final light = isLightTheme;
    final heroAccent = light ? AppColors.primary : tier.inkPrimary;
    final heroWash = light ? AppColors.primaryContainer : tier.inkPrimary;
    // Tema gelap: dasar hero tembus supaya langit waktu sholat terlihat
    // (The Langit Waktu Rule). Alpha dikunci test/sky_contrast_test.dart.
    final heroBase = light
        ? AppColors.surfaceContainerLow
        : AppColors.surfaceContainerLow.withValues(alpha: AppSky.heroSkyAlpha);
    return Container(
      key: const Key('home-hero-card'),
      // Tanpa boxShadow: kartu tembus di tema gelap, glow emerald di bawahnya
      // akan terlihat sebagai kabut hijau di dalam kartu.
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: heroBase,
                    gradient: RadialGradient(
                      center: Alignment.topRight,
                      radius: 1.4,
                      colors: [
                        heroWash.withValues(alpha: light ? 0.62 : 0.14),
                        heroBase,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(AppRadius.xl),
                    border: Border.all(
                      color: AppColors.primary.withValues(
                        alpha: light ? 0.22 : 0.45,
                      ),
                      width: light ? 1.0 : 1.5,
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  key: const Key('home-hero-pattern'),
                  painter: _IslamicHeroPatternPainter(
                    color: heroAccent,
                    opacity: light ? 0.05 : 0.09,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _RankMedallion(tier: tier, light: light),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Tinta biasa, bukan warna tier: sebagian tier
                            // (mis. Mythic Immortal #111827) tidak terbaca di
                            // kartu gelap. Identitas tier dibawa medali + bar.
                            Text(
                              GameService.getRankTitle(info.level),
                              style: AppText.titleLg().copyWith(
                                color: AppColors.onSurface,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    l10n.homeLevelShort(info.level),
                                    style: AppText.labelCaps().copyWith(
                                      color: AppColors.onSurfaceVariant,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                AnimatedCount(
                                  value: info.xpInCurrentLevel,
                                  suffix: ' / ${info.xpNeededForNextLevel}',
                                  style: AppText.bodyMd().copyWith(
                                    color: AppColors.primary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    child: Container(
                      // Tanpa ini Container menciut ke lebar isian dan jalur
                      // kosongnya hilang.
                      width: double.infinity,
                      height: 10,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(
                          begin: 0,
                          end: info.progress.clamp(0.0, 1.0),
                        ),
                        duration: const Duration(milliseconds: 500),
                        curve: Curves.easeOutCubic,
                        builder: (context, progress, child) =>
                            FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: progress,
                              child: child,
                            ),
                        child: Container(
                          key: const Key('home-xp-progress-fill'),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [tier.inkPrimary, tier.inkSecondary],
                            ),
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                            boxShadow: light
                                ? null
                                : [
                                    BoxShadow(
                                      color: tier.inkPrimary.withValues(
                                        alpha: 0.5,
                                      ),
                                      blurRadius: 8,
                                      spreadRadius: 1,
                                    ),
                                  ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: AnimatedCount(
                      value: info.xpNeededForNextLevel - info.xpInCurrentLevel,
                      suffix:
                          ' ${AppL10n.of(context).homeXpToNextRank}',
                      style: AppText.labelCaps().copyWith(
                        color: AppColors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// ponytail: one pill untuk keempat side quest.
  /// Flat tint (tanpa shadow) — kosakata RPG tetap, chrome hilang.
  Widget _xpPill(
    int xp,
    Color accent,
    Color onAccent, {
    bool done = false,
  }) {
    final l10n = AppL10n.of(context);
    final muted = AppColors.onSurfaceVariant;
    final fg = done ? muted : accent;
    final bg = done
        ? AppColors.surfaceContainerHigh.withValues(alpha: 0.6)
        : accent.withValues(alpha: 0.14);
    final label = done ? l10n.homeCapsDone : '+$xp XP';
    final glyph = done ? AppIcons.check : AppIcons.bolt;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm + 2,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(glyph, size: 12, color: fg),
          const SizedBox(width: 3),
          Text(
            label,
            style: AppText.labelCapsSm().copyWith(
              color: fg,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _questList() {
    final claimable = _state.quests
        .where((q) => q.completed && !q.claimed)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HudHeader(
          AppL10n.of(context).homeQuestDaily,
          meta: claimable > 0
              ? AppL10n.of(context).homeQuestClaimable(claimable)
              : null,
          accent: claimable > 0 ? AppColors.primary : null,
        ),
        ..._state.quests.map(
          (q) => Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: _questCard(q),
          ),
        ),
      ],
    );
  }

  Widget _questCard(Quest q) {
    final l10n = AppL10n.of(context);
    final claimable = q.completed && !q.claimed;
    final isClaiming = _claimingQuestId == q.id;
    return AnimatedScale(
      scale: isClaiming ? 1.04 : 1.0,
      duration: const Duration(milliseconds: 250),
      curve: Curves.elasticOut,
      child: PressableScale(
        onTap: claimable ? () => _claimQuest(q) : null,
        child: ShimmerSweep(
          enabled: claimable,
          radius: AppRadius.lg,
          color: AppColors.primary,
          child: Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: q.claimed
                  ? AppColors.surfaceContainerLow.withValues(alpha: 0.5)
                  : (claimable
                        ? AppColors.primary.withValues(alpha: 0.08)
                        : AppColors.surfaceContainerLow),
              borderRadius: BorderRadius.circular(AppRadius.xxl),
              border: claimable
                  ? Border.all(
                      color: AppColors.primary.withValues(
                        alpha: isClaiming ? 0.9 : 0.45,
                      ),
                    )
                  : null,
            ),
            child: Row(
              children: [
                Icon(
                  q.claimed
                      ? AppIcons.checkCircle
                      : (q.completed
                            ? AppIcons.cardGiftcard
                            : AppIcons.radioButtonUnchecked),
                  color: q.claimed
                      ? AppColors.onSurfaceVariant
                      : AppColors.primary,
                  size: 22,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        q.localizedDesc(AppL10n.of(context)),
                        style: AppText.bodyMd().copyWith(
                          color: q.claimed
                              ? AppColors.onSurfaceVariant
                              : AppColors.onBackground,
                          decoration: q.claimed
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                      Text(
                        '${q.progress}/${q.target} • +${q.xpReward} XP',
                        style: AppText.labelCapsSm().copyWith(
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (claimable)
                  _claimChip(l10n)
                else if (q.claimed)
                  Icon(
                    AppIcons.check,
                    color: AppColors.onSurfaceVariant,
                    size: 18,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sideQuest(BuildContext context) {
    final sedekahDone = GameService.isPrayerCheckedToday('sedekah');
    final sideDone = [
      sedekahDone,
      GameService.tilawahDoneToday,
      GameService.isPrayerCheckedToday('zikir100'),
      GameService.isPrayerCheckedToday('hadis5'),
    ];
    final sideCount = sideDone.where((d) => d).length;
    const xp = 15;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HudHeader(
          AppL10n.of(context).homeSideQuestTitle,
          meta: '$sideCount/${sideDone.length}',
        ),
        PressableScale(
          onTap: () => _togglePrayer('sedekah', 'sedekah'),
          child: FlatCard(
            child: Row(
              children: [
                Icon(AppIcons.favorite, color: AppColors.error, size: 26),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppL10n.of(context).homeSideSedekah,
                        style: AppText.titleLg().copyWith(
                          fontSize: 16,
                          color: sedekahDone
                              ? AppColors.onSurfaceVariant
                              : AppColors.onSurface,
                        ),
                      ),
                      Text(
                        sedekahDone
                            ? AppL10n.of(context).homeSideDone
                            : AppL10n.of(context).homeSideSedekahSub,
                        style: AppText.bodyMd().copyWith(
                          color: AppColors.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                _xpPill(
                  xp,
                  AppColors.error,
                  AppColors.onError,
                  done: sedekahDone,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // Baca Quran — auto-claim dari sistem XP Quran (10 ayat/hari), read-only.
        Builder(builder: (_) {
          final qx = GameService.current.quranXp;
          final ayat =
              qx.date == GameService.todayStr() ? qx.readAyatTotal : 0;
          final done = GameService.tilawahDoneToday;
          return FlatCard(
            child: Row(
              children: [
                Icon(AppIcons.menuBook, color: AppColors.tertiary, size: 26),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppL10n.of(context).homeSideQuran,
                        style: AppText.titleLg().copyWith(
                          fontSize: 16,
                          color: done
                              ? AppColors.onSurfaceVariant
                              : AppColors.onSurface,
                        ),
                      ),
                      Text(
                        done
                            ? AppL10n.of(context).homeSideDone
                            : AppL10n.of(context).homeSideQuranSub(
                                ayat.clamp(0, GameService.quranSideQuestAyat),
                                GameService.quranSideQuestAyat,
                              ),
                        style: AppText.bodyMd().copyWith(
                          color: AppColors.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                _xpPill(
                  xp,
                  AppColors.tertiary,
                  AppColors.onTertiary,
                  done: done,
                ),
              ],
            ),
          );
        }),
        const SizedBox(height: AppSpacing.sm),
        // Dzikir 100x — auto-claim saat counter mencapai goal, read-only.
        Builder(builder: (_) {
          final count = GameService.zikirCountToday;
          final done = GameService.isPrayerCheckedToday('zikir100');
          return FlatCard(
            child: Row(
              children: [
                Icon(
                  AppIcons.selfImprovement,
                  color: AppColors.primary,
                  size: 26,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppL10n.of(context).homeSideDzikir,
                        style: AppText.titleLg().copyWith(
                          fontSize: 16,
                          color: done
                              ? AppColors.onSurfaceVariant
                              : AppColors.onSurface,
                        ),
                      ),
                      Text(
                        done
                            ? AppL10n.of(context).homeSideDone
                            : AppL10n.of(context).homeSideDzikirSub(
                                count,
                                GameService.zikirGoal,
                              ),
                        style: AppText.bodyMd().copyWith(
                          color: AppColors.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                _xpPill(
                  xp,
                  AppColors.primary,
                  AppColors.onPrimary,
                  done: done,
                ),
              ],
            ),
          );
        }),
        const SizedBox(height: AppSpacing.sm),
        // Belajar Hadis — auto-claim 5 hadis (dwell ≥5 dtk per hadis), read-only.
        Builder(builder: (_) {
          final count = GameService.hadisReadToday;
          final done = GameService.isPrayerCheckedToday('hadis5');
          return PressableScale(
            pressedScale: 0.97,
            onTap: () async {
              await Navigator.push(
                  context, MaterialPageRoute(builder: (_) => const HadisScreen()));
              if (mounted) setState(() {});
            },
            child: FlatCard(
              child: Row(
                children: [
                  Icon(
                    done ? AppIcons.checkCircle : AppIcons.autoStories,
                    color: done
                        ? AppColors.secondaryFixed
                        : AppColors.onSurfaceVariant,
                    size: 26,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppL10n.of(context).homeSideHadis,
                          style: AppText.titleLg().copyWith(
                            fontSize: 16,
                            color: done
                                ? AppColors.onSurfaceVariant
                                : AppColors.onSurface,
                          ),
                        ),
                        Text(
                          done
                              ? AppL10n.of(context).homeSideDone
                              : AppL10n.of(context).homeSideHadisSub(
                                  count.clamp(
                                    0,
                                    GameService.hadisSideQuestTarget,
                                  ),
                                  GameService.hadisSideQuestTarget,
                                ),
                          style: AppText.bodyMd().copyWith(
                            color: AppColors.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _xpPill(
                    xp,
                    AppColors.secondaryFixed,
                    AppColors.onSurface,
                    done: done,
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  // ── Quick actions: pintasan ke Hadis / Doa / Kiblat / Dzikir / Renungan /
  //    Hari Penting ──
  // ponytail: dulu tersebar (Hadis+Doa di tab Belajar, Kiblat di tab Jadwal,
  // Dzikir & Renungan sebagai section di Home) — sekarang dikumpulkan di satu
  // deret supaya Home ringkas dan semuanya sejangkauan jempol. Hari Penting
  // menyusul dari header tab Jadwal (dipindah, bukan disalin: satu jalan masuk).

  Widget _quickActions() {
    // ponytail: label 'Renungan' (bukan 'Highlight') — halaman tujuannya sudah
    // berjudul "Renungan Hari Ini", dan 'Highlight' bertabrakan dengan kutipan
    // artikel Belajar + sorot hasil cari Quran. Ikonnya buku, bukan sparkle
    // (glyph generik "AI/ajaib").
    // [daily] menandai tile yang punya progres harian → satu-satunya yang bisa
    // dapat badge. Dulu ditentukan dengan membandingkan STRING label; sekarang
    // flag eksplisit supaya label boleh berubah tanpa diam-diam mematikan badge.
    final actions =
        <({IconData icon, String label, VoidCallback onTap, bool daily})>[
      (
        icon: AppIcons.autoStories,
        label: AppL10n.of(context).homeQuickHadis,
        onTap: () => _push(const HadisScreen()),
        daily: false,
      ),
      (
        icon: AppIcons.volunteerActivism,
        label: AppL10n.of(context).homeQuickDoa,
        onTap: () => _push(const DoaScreen()),
        daily: false,
      ),
      (
        icon: AppIcons.sparkle,
        label: AppL10n.of(context).homeQuickAsma,
        onTap: () => _push(const AsmaScreen()),
        daily: false,
      ),
      (
        icon: AppIcons.explore,
        label: AppL10n.of(context).homeQuickKiblat,
        onTap: _openQibla,
        daily: false,
      ),
      (
        icon: AppIcons.dotsNine,
        label: AppL10n.of(context).homeQuickDzikir,
        onTap: () => _push(const DzikirScreen()),
        daily: false,
      ),
      (
        icon: AppIcons.menuBookOutlined,
        label: AppL10n.of(context).homeQuickRenungan,
        onTap: () => _push(const DailyHighlightScreen()),
        daily: true,
      ),
      (
        icon: AppIcons.calendarMonth,
        label: AppL10n.of(context).homeQuickHariPenting,
        onTap: () => _push(const HariPentingScreen()),
        daily: false,
      ),
      // Ayat Rekomendasi. Label sengaja "Rekomendasi" saja: nama penuh tidak
      // muat di kolom kisi. Judul halamannya tetap lengkap (l10n.situasiTitle).
      // Ikon: menuBook (bukan autoStories — sudah dipakai tile Hadis).
      (
        icon: AppIcons.menuBook,
        label: AppL10n.of(context).homeQuickRekomendasi,
        onTap: () => _push(const AyatSituasiScreen()),
        daily: false,
      ),
    ];
    // Renungan satu-satunya tile dengan state harian → satu-satunya yang dapat
    // badge. Sisanya pintasan statis. ponytail: kalau nanti ada tile ke-2 yang
    // butuh progres, pindahkan angka ini ke badge per-tile.
    final renunganDone =
        GameService.bitCount(GameService.highlightSwipeClaimedToday);
    final tiles = [
      for (final a in actions)
        (
          icon: a.icon,
          label: a.label,
          onTap: a.onTap,
          done: a.daily &&
              renunganDone == GameService.highlightSwipeMaxPages,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        HudHeader(
          AppL10n.of(context).homeQuickActions,
          meta: renunganDone > 0
              ? AppL10n.of(context).homeQuickActionsMeta(
                  renunganDone,
                  GameService.highlightSwipeMaxPages,
                )
              : null,
          accent: renunganDone == GameService.highlightSwipeMaxPages
              ? AppColors.primary
              : null,
        ),
        // Kisi 4 x 2 langsung di kanvas: kartu + tile + chip ikon dulu tiga
        // lapis kotak untuk satu ikon.
        Column(
          key: const Key('home-quick-grid'),
          children: [
            for (var i = 0; i < tiles.length; i += _quickColumns)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var c = i; c < i + _quickColumns; c++)
                    Expanded(
                      child: c < tiles.length
                          ? _actionTile(
                              tiles[c].icon,
                              tiles[c].label,
                              tiles[c].onTap,
                              done: tiles[c].done,
                            )
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
          ],
        ),
      ],
    );
  }

  static const _quickColumns = 4;

  /// [done] → badge cek emas di pojok ikon (dipakai Renungan setelah 4/4).
  Widget _actionTile(
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool done = false,
  }) {
    final style = AppText.bodySm().copyWith(color: AppColors.onSurface);
    // Di atas 1,3x kata seperti "Penting" lebih lebar dari kolomnya dan patah
    // di tengah kata.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    final text = Text(
      label,
      style: style,
      textScaler: scaler,
      textAlign: TextAlign.center,
      maxLines: 2,
    );
    return PressableScale(
      pressedScale: 0.95,
      onTap: onTap,
      child: Container(
        color: Colors.transparent, // seluruh kolom menangkap sentuhan
        // Tanpa padding samping: "Rekomendasi" butuh 79 dari 82dp di layar 360.
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Column(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(icon, size: 28, color: AppColors.primary),
                if (done)
                  Positioned(
                    right: -5,
                    top: -3,
                    child: Icon(
                      AppIcons.checkCircle,
                      size: 14,
                      color: AppColors.secondaryFixed,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            // Tinggi dua baris untuk semua tile supaya kisinya rata walau
            // hanya sebagian label yang membungkus.
            SizedBox(
              height:
                  (scaler.scale(style.fontSize!) * style.height! * 2)
                      .ceilToDouble(),
              width: double.infinity,
              // Dua kata membungkus; satu kata panjang ("Recommended") tidak
              // bisa dibungkus, jadi disusutkan daripada terpotong.
              child: label.contains(' ')
                  ? text
                  : FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.topCenter,
                      child: text,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _push(Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen))
        .then((_) {
      if (mounted) setState(() {});
    });
  }

  /// Kiblat butuh nama kota — diambil dari lokasi tersimpan (default Jakarta,
  /// sama seperti tab Jadwal).
  Future<void> _openQibla() async {
    final loc = await PrayerService.loadLocation();
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => QiblaScreen(
          cityName: loc?.name ?? AppL10n.of(context).homeDefaultCity,
        ),
      ),
    );
  }


  // ─── Daily Reward Chest ───
  /// Satu baris. Jumlah wajib tidak diulang di sini — sudah di panggung.
  Widget _dailyChest() {
    final l10n = AppL10n.of(context);
    final isOpened = GameService.isDailyChestOpened;
    final isReady = GameService.isDailyChestAvailable;
    final (emoji, label, subtitle) = isOpened
        ? ('📭', l10n.homeChestOpenedLabel, l10n.homeChestOpenedSub)
        : isReady
        ? ('🎁', l10n.homeChestReadyLabel, l10n.homeChestReadySub)
        : ('🔒', l10n.homeChestTitle, l10n.homeChestLocked);

    return PressableScale(
      onTap: isReady ? _claimChest : null,
      child: ShimmerSweep(
        enabled: isReady,
        color: AppColors.goldFill,
        child: FlatCard(
          key: const Key('home-daily-chest'),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            children: [
              Text(emoji, style: const TextStyle(fontSize: 24)),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Emas = hadiah; tombolnya tetap emerald.
                    Text(
                      label,
                      style: AppText.labelCapsSm().copyWith(
                        color: isReady
                            ? AppColors.goldInk
                            : AppColors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: AppText.bodyMd().copyWith(
                        color: AppColors.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
              if (isReady) ...[
                const SizedBox(width: AppSpacing.sm),
                _claimChip(l10n),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Penanda "bisa diklaim" — dipakai quest harian dan peti.
  Widget _claimChip(AppL10n l10n) => Container(
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 4),
    decoration: BoxDecoration(
      color: AppColors.primary,
      borderRadius: BorderRadius.circular(AppRadius.xl),
    ),
    child: Text(
      l10n.homeCapsClaim,
      style: AppText.labelCapsSm().copyWith(color: AppColors.onPrimary),
    ),
  );

  void _claimChest() async {
    final reveal = await GameService.claimDailyChest();
    if (!mounted || reveal == null) return;
    setState(() {});
    // Selebrasi ala side quest announcer (GlassPanel + confetti). Level-up
    // dari claim chest tetap lewat NaikLevelScreen setelah popup ditutup.
    final full = GameService.isDailyChestFull;
    if (mounted && reveal.levelsGained > 0) {
      await showChestAnnouncer(
        context,
        reveal,
        full: full,
      );
      // Laju sama seperti alur claim sholat: level screen setelahnya.
      if (mounted) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => NaikLevelScreen(
              levelsGained: reveal.levelsGained,
              source: AppL10n.of(context).homeChestTitle,
            ),
          ),
        );
      }
    } else if (mounted) {
      await showChestAnnouncer(context, reveal, full: full);
    }
  }

  /// 15: banner "Shield aktif kemarin" sekali per hari (SharedPreferences).
  /// Trigger: kemarin ada di freezeSavedDates.
  Future<void> _maybeShowShieldSaved() async {
    // Pakai kunci tanggal produksi (yang jam < 3 dianggap hari kemarin),
    // kalau tidak: (a) banner tidak muncul di jendela 00:00-02:59, dan
    // (b) penanda "sekali per hari" false → banner muncul dua kali.
    final yesterday = GameService.dailyDateKey(
      DateTime.now().subtract(const Duration(days: 1)),
    );
    if (!GameService.current.freezeSavedDates.contains(yesterday)) return;
    final p = await SharedPreferences.getInstance();
    final today = GameService.dailyDateKey(DateTime.now());
    if (p.getString('shield_banner_date') == today) return;
    await p.setString('shield_banner_date', today);
    if (!mounted) return;
    final l10n = AppL10n.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('❄️ ${l10n.freezeForgiveBody}'),
        duration: const Duration(seconds: 5),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }


}

class _RankMedallion extends StatelessWidget {
  final TierVisualConfig tier;
  final bool light;

  const _RankMedallion({required this.tier, required this.light});

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Container(
          key: const Key('home-rank-medallion'),
          width: 52,
          height: 52,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: light ? AppColors.primary : null,
            gradient: light
                ? null
                : LinearGradient(colors: [tier.inkPrimary, tier.inkSecondary]),
            boxShadow: light
                ? null
                : [
                    BoxShadow(
                      color: tier.inkPrimary.withValues(alpha: 0.28),
                      blurRadius: 12,
                    ),
                  ],
          ),
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: light
                  ? AppColors.primaryContainer
                  : AppColors.surfaceContainer,
            ),
            child: SizedBox.square(
              dimension: 52,
              child: Center(
                child: SizedBox.square(
                  dimension: 24,
                  child: CustomPaint(
                    painter: _IslamicHeroPatternPainter(
                      color: light ? AppColors.primary : tier.inkPrimary,
                      opacity: 1,
                      singleStar: true,
                    ),
                  ),
                ),
                // ponytail: teks 'LV N' fontSize 8 DIHAPUS dari sini — di bawah
                // baseline 12sp Material, dibungkus ExcludeSemantics (screen
                // reader tak melihatnya), dan menggandakan level yang sudah
                // terbaca di baris XP. Satu tempat, 12px, aksesibel.
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _IslamicHeroPatternPainter extends CustomPainter {
  final Color color;
  final double opacity;
  final bool singleStar;

  const _IslamicHeroPatternPainter({
    required this.color,
    required this.opacity,
    this.singleStar = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    Path star(Offset center, double outerRadius) {
      final path = Path();
      for (var i = 0; i < 16; i++) {
        final radius = i.isEven ? outerRadius : outerRadius * 0.42;
        final angle = -math.pi / 2 + i * math.pi / 8;
        final point = Offset(
          center.dx + math.cos(angle) * radius,
          center.dy + math.sin(angle) * radius,
        );
        if (i == 0) {
          path.moveTo(point.dx, point.dy);
        } else {
          path.lineTo(point.dx, point.dy);
        }
      }
      return path..close();
    }

    final paint = Paint()
      ..style = singleStar ? PaintingStyle.fill : PaintingStyle.stroke
      ..strokeWidth = 1;
    if (singleStar) {
      paint.color = color.withValues(alpha: opacity);
      canvas.drawPath(
        star(
          Offset(size.width / 2, size.height / 2),
          size.shortestSide / 2,
        ),
        paint,
      );
      return;
    }

    final startX = size.width * 0.42;
    const spacing = 40.0;
    for (var y = 0.0; y <= size.height + spacing; y += spacing) {
      for (var x = startX; x <= size.width + spacing; x += spacing) {
        final fade = ((x - startX) / (size.width - startX)).clamp(0.2, 1.0);
        paint.color = color.withValues(alpha: opacity * fade);
        canvas.drawPath(star(Offset(x, y), 13), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _IslamicHeroPatternPainter old) =>
      old.color != color ||
      old.opacity != opacity ||
      old.singleStar != singleStar;
}

/// Bonus Quest Sunnah — collapsible. Collapsed (default) hanya menampilkan
/// row yang sedang aktif (on-time) atau sudah selesai hari ini; tap chevron
/// memperluas ke daftar lengkap. State expand in-memory saja (YAGNI persist).
class _BonusQuest extends StatefulWidget {
  final GameState state;
  final void Function(String id) onToggle;
  const _BonusQuest({required this.state, required this.onToggle});

  @override
  State<_BonusQuest> createState() => _BonusQuestState();
}

class _BonusQuestState extends State<_BonusQuest> {
  bool _expanded = false;

  static const _items = _sunnahQuests;

  @override
  Widget build(BuildContext context) {
    final t = widget.state.timings;
    final doneCount =
        _items.where((it) => GameService.isPrayerCheckedToday(it.$1)).length;

    // ponytail: collapsed = on-time ATAU selesai; kalau kosong (mis. lewat
    // tengah hari, belum ibadah), fallback tampilkan semua biar kartu tak kosong.
    var visible = _items
        .where((it) =>
            GameService.isPrayerCheckedToday(it.$1) ||
            GameService.isSunnahOnTime(it.$1, t))
        .toList();
    if (visible.isEmpty) visible = List.of(_items);
    final shown = _expanded ? _items : visible;
    final l10n = AppL10n.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onTap: () => setState(() => _expanded = !_expanded),
          behavior: HitTestBehavior.opaque,
          child: Row(
            children: [
              Expanded(
                child: HudHeader(
                  l10n.homeBonusQuestSunnah,
                  meta: '$doneCount/${_items.length}',
                ),
              ),
              AnimatedRotation(
                turns: _expanded ? 0.5 : 0,
                duration: const Duration(milliseconds: 200),
                child: Icon(
                  AppIcons.expandMore,
                  size: 18,
                  color: AppColors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeInOut,
          child: Column(
            children: [
              for (final it in shown)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: _bonusRow(
                    _sunnahText(it.$1, l10n).$1,
                    _sunnahText(it.$1, l10n).$2,
                    it.$2,
                    AppColors.secondaryFixed,
                    completed: GameService.isPrayerCheckedToday(it.$1),
                    active: !GameService.isPrayerCheckedToday(it.$1) &&
                        GameService.isSunnahOnTime(it.$1, t),
                    // ponytail: catch-up = telat tapi belum di-claim hari ini.
                    // Bukan locked (bisa dipencet), bukan on-time aktif —
                    // barisnya redup DAN pill-nya "+10 XP" bukan "+15 XP"
                    // supaya user tahu hadiahnya lebih kecil dari on-time.
                    catchUp: !GameService.isPrayerCheckedToday(it.$1) &&
                        !GameService.isSunnahOnTime(it.$1, t) &&
                        _expanded,
                    locked: false,
                    onTap: () => widget.onToggle(it.$1),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bonusRow(
    String name,
    String sub,
    IconData icon,
    Color color, {
    bool locked = false,
    bool completed = false,
    bool active = false,
    bool catchUp = false,
    VoidCallback? onTap,
    int xp = 15,
  }) {
    // Catch-up: baris sedikit redup; pill XP-nya jadi +10 (bukan +15) supaya
    // user tahu hadiah telat lebih kecil — tapi row-nya tetap bisa dipencet.
    final xpShown = catchUp ? GameService.sunnahCatchUpXp : xp;
    final dimmed = (locked && !completed) || catchUp;
    final iconColor = completed
        ? color
        : (locked
              ? AppColors.onSurfaceVariant
              : (active ? color : AppColors.onSurfaceVariant));
    return PressableScale(
      onTap: locked ? null : onTap,
      child: Opacity(
        opacity: dimmed ? 0.45 : 1.0,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: active
                ? color.withValues(alpha: 0.06)
                : AppColors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(AppRadius.xxl),
            border: active
                ? Border.all(color: color.withValues(alpha: 0.45))
                : null,
          ),
          child: Row(
            children: [
              Icon(icon, color: iconColor, size: 22),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: AppText.bodyMd().copyWith(
                        color: completed
                            ? AppColors.onSurfaceVariant
                            : AppColors.onSurface,
                      ),
                    ),
                    Text(
                      sub,
                      style: AppText.bodySm().copyWith(
                        color: AppColors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              _xpPillSmall(xpShown, color, AppColors.onSecondary,
                  done: completed, locked: locked),
            ],
          ),
        ),
      ),
    );
  }

  Widget _xpPillSmall(int xp, Color color, Color onColor,
      {bool done = false, bool locked = false}) {
    final l10n = AppL10n.of(context);
    // Sama dengan _xpPill quest wajib: DONE + centang saat sudah di-claim.
    // Latar = pill airy (tint aksen), bukan aksen pekat. Accent yang masuk
    // sini bisa token INK (secondaryFixed = coklat tua di light theme) —
    // dipakai solid, pillnya jadi satu-satunya kotak gelap di kartu terang.
    final fill = color.withValues(alpha: 0.14);
    final accent = pillInk(color, fill);
    final fg = locked
        ? AppColors.onSurfaceVariant.withValues(alpha: 0.7)
        : (done ? AppColors.onSurfaceVariant : accent);
    final bg = locked || done
        ? AppColors.surfaceContainerHigh.withValues(alpha: 0.6)
        : fill;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (done) ...[
            Icon(AppIcons.check, size: 12, color: fg),
            const SizedBox(width: 2),
          ],
          Text(
            done ? l10n.homeCapsDone : '+$xp XP',
            style: AppText.labelCapsSm().copyWith(color: fg),
          ),
        ],
      ),
    );
  }

  /// Warna teks di atas pill ber-tint [fill]: aksen apa adanya kalau cukup
  /// kontras, kalau tidak digelapkan sampai aman dibaca.
  static Color pillInk(Color accent, Color fill) {
    if (_contrast(accent, fill) >= 4.5) return accent;
    final darker = Color.lerp(accent, const Color(0xFF000000), 0.35)!;
    return _contrast(darker, fill) >= 4.5 ? darker : AppColors.onSurface;
  }

  static double _contrast(Color a, Color b) {
    double lin(double c) =>
        c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
    double lum(Color c) =>
        0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b);
    final la = lum(a), lb = lum(b);
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }
}
