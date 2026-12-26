import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../services/game_service.dart';
import '../services/home_focus.dart';
import '../services/sky_phase.dart';
import '../theme/app_icons.dart';
import '../theme/app_theme.dart';
import 'common.dart';
import 'home_sky.dart';

/// Nama sholat wajib untuk UI, dari ARB. Dzuhur tampil sebagai Jumat di hari
/// Jumat.
String wajibLabel(String key, AppL10n l10n) => switch (key) {
  'subuh' => l10n.prayerSubuh,
  'dzuhur' => GameService.isFridayToday ? l10n.prayerJumat : l10n.prayerDzuhur,
  'ashar' => l10n.prayerAshar,
  'maghrib' => l10n.prayerMaghrib,
  'isya' => l10n.prayerIsya,
  _ => key,
};

/// Panggung sholat di puncak Home: sholat sekarang, hitung mundur, satu aksi,
/// dan lima titik sholat. Tanpa kartu — langit waktu sholat adalah latarnya.
///
/// Hanya menggambar [homeFocusAt] dan meneruskan ketukan; semua pencatatan
/// tetap di HomeTab.
class HomeStage extends StatefulWidget {
  final GameState state;
  final String nickname;
  final ValueChanged<String> onPrayerTap;
  final VoidCallback onOpenChest;

  const HomeStage({
    super.key,
    required this.state,
    required this.nickname,
    required this.onPrayerTap,
    required this.onOpenChest,
  });

  @override
  State<HomeStage> createState() => _HomeStageState();
}

class _HomeStageState extends State<HomeStage> with WidgetsBindingObserver {
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    // Hitung mundur per menit, pola yang sama dengan AmbientBackground.
    _tick = Timer.periodic(
      const Duration(minutes: 1),
      (_) => setState(() {}),
    );
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _tick.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final timings = widget.state.timings;
    final haid = widget.state.haidMode;
    final focus = homeFocusAt(
      timings,
      GameService.nowHHmm(),
      logged: {
        for (final p in GameService.wajibList)
          if (GameService.isPrayerCheckedToday(p)) p,
      },
      haid: haid,
      chestAvailable: GameService.isDailyChestAvailable,
    );
    final phase = skyPhaseAt(timings, GameService.nowHHmm());
    final moon =
        !isLightTheme &&
        (phase == SkyPhase.maghrib || phase == SkyPhase.isya);
    final next = GameService.nextPrayerInfo(timings, l10n);
    // Judulnya sudah sholat berikutnya → sebut jamnya, bukan namanya lagi.
    final lead = !focus.allDone && focus.title == focus.next
        ? next.time
        : wajibLabel(focus.next, l10n);

    return Column(
      key: const Key('home-stage'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _greeting(l10n),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Semantics(
                        header: true,
                        child: Text(
                          focus.allDone
                              ? l10n.homeStageAllDone
                              : wajibLabel(focus.title, l10n),
                          maxLines: 1,
                          style: AppText.displayHero(
                            40,
                          ).copyWith(color: AppColors.onSurface),
                        ),
                      ),
                    ),
                  ),
                  if (focus.titleDone && !focus.allDone) ...[
                    const SizedBox(width: AppSpacing.sm),
                    Icon(
                      AppIcons.checkCircle,
                      color: AppColors.primary,
                      size: 28,
                      semanticLabel: l10n.homeDotDone,
                    ),
                  ],
                ],
              ),
            ),
            if (moon) ...[
              const SizedBox(width: AppSpacing.sm),
              const CrescentMoon(),
              const SizedBox(width: AppSpacing.lg),
            ],
          ],
        ),
        Text(
          '$lead · ${next.countdown}',
          key: const Key('home-stage-time'),
          style: AppText.bodyLg().copyWith(
            color: AppColors.tertiary,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (haid) ...[
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Icon(
                AppIcons.acUnit,
                size: 20,
                color: AppColors.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  l10n.profilCycleFrozenMeta,
                  style: AppText.bodyMd().copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
        if (focus.action != StageAction.none) ...[
          const SizedBox(height: AppSpacing.md),
          _action(focus, l10n),
        ],
        const SizedBox(height: AppSpacing.md),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final p in GameService.wajibList)
              Expanded(
                child: _PrayerDotButton(
                  key: Key('home-dot-$p'),
                  label: wajibLabel(p, l10n),
                  time: GameService.adzanFor(p, timings),
                  dot: focus.dots[p]!,
                  onTap: () => widget.onPrayerTap(p),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _greeting(AppL10n l10n) {
    final streak = '${widget.state.heroStreak.current} ${l10n.homeUnitDays}';
    return Row(
      children: [
        Expanded(
          child: Text(
            l10n.homeGreeting(
              widget.nickname.isEmpty
                  ? l10n.onbDefaultNickname
                  : widget.nickname,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.bodyMd().copyWith(color: AppColors.onSurfaceVariant),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Semantics(
          label: '${l10n.homeCapsStreak} $streak',
          excludeSemantics: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                AppIcons.localFireDepartment,
                size: 18,
                color: AppColors.goldInk,
              ),
              const SizedBox(width: AppSpacing.base),
              Text(
                streak,
                style: AppText.bodyMd().copyWith(
                  color: AppColors.goldInk,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _action(HomeFocus focus, AppL10n l10n) {
    const key = Key('home-stage-action');
    final prayer = focus.actionPrayer;
    if (prayer == null) {
      return HeroButton(
        key: key,
        label: l10n.homeStageOpenChest,
        onPressed: widget.onOpenChest,
      );
    }
    return HeroButton(
      key: key,
      label: l10n.homeStageLog(
        wajibLabel(prayer, l10n),
        GameService.wajibXp[prayer]!,
      ),
      onPressed: () => widget.onPrayerTap(prayer),
    );
  }
}

/// Satu titik sholat. Bentuk dalam lingkaran selalu berbeda per keadaan, jadi
/// warnanya bukan satu-satunya penanda.
class _PrayerDotButton extends StatelessWidget {
  final String label;
  final String time;
  final PrayerDot dot;
  final VoidCallback onTap;

  const _PrayerDotButton({
    super.key,
    required this.label,
    required this.time,
    required this.dot,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final now = dot == PrayerDot.now;
    final stateText = switch (dot) {
      PrayerDot.done => l10n.homeDotDone,
      PrayerDot.now => l10n.homeDotNow,
      PrayerDot.missed => l10n.homeDotMissed,
      PrayerDot.locked => l10n.homeDotLocked,
    };
    final ring = switch (dot) {
      PrayerDot.done || PrayerDot.missed => AppColors.primary,
      PrayerDot.now => AppColors.tertiary,
      PrayerDot.locked => AppColors.onSurfaceVariant,
    };
    final mark = switch (dot) {
      PrayerDot.done => Icon(
        AppIcons.check,
        size: 18,
        color: AppColors.onPrimary,
      ),
      PrayerDot.now => SizedBox.square(
        dimension: 12,
        child: DecoratedBox(
          decoration: BoxDecoration(color: ring, shape: BoxShape.circle),
        ),
      ),
      PrayerDot.missed => Icon(AppIcons.plus, size: 16, color: ring),
      PrayerDot.locked => null,
    };

    return Semantics(
      button: true,
      label: '$label, $time, $stateText',
      onTap: onTap,
      excludeSemantics: true,
      child: PressableScale(
        onTap: onTap,
        child: Container(
          // Transparan tapi tetap menangkap sentuhan di seluruh kolom.
          color: Colors.transparent,
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: Column(
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: dot == PrayerDot.done ? AppColors.primary : null,
                  border: Border.all(color: ring),
                ),
                child: mark,
              ),
              const SizedBox(height: AppSpacing.base),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: AppText.bodySm().copyWith(
                    color: now
                        ? AppColors.tertiary
                        : AppColors.onSurfaceVariant,
                    fontWeight: now ? FontWeight.w600 : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
