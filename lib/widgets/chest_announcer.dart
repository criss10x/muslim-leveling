import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../services/game_service.dart';
import 'common.dart';
import '../theme/app_icons.dart';
import '../l10n/app_localizations.dart';

/// Popup selebrasi chest harian setelah kelima sholat wajib tuntas — pola
/// sama dengan SideQuestAnnouncerOverlay (GlassPanel + confetti + Announcer
/// Gate) dan menggantikan dialog reveal yang datar.
///
/// Konten tetap dari [ChestRevealState]; yang berubah hanya pembungkus
/// selebrasinya. Mini chest (3-4/5 wajib) tampil lebih tenang: tanpa
/// confetti, karena memuji 3/5 dengan selebrasi penuh itu berbohong.
Future<void> showChestAnnouncer(
  BuildContext context,
  ChestRevealState reveal, {
  required bool full,
}) async {
  await showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: AppL10n.of(context).chestBarrier,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 350),
    transitionBuilder: (_, anim, __, child) => FadeTransition(
      opacity: anim,
      child: ScaleTransition(
        scale: CurvedAnimation(parent: anim, curve: Curves.easeOutBack),
        child: child,
      ),
    ),
    pageBuilder: (ctx, _, __) => Center(
      child: Material(
        color: Colors.transparent,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: _ChestPanel(reveal: reveal, full: full),
            ),
            // Confetti hanya untuk chest penuh (5/5 wajib) dan menghormati
            // preference reduced motion — sama dengan side quest.
            if (!MediaQuery.of(ctx).disableAnimations && full)
              const Positioned.fill(
                child: IgnorePointer(
                  child: ConfettiBurst(particleCount: 45),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _ChestPanel extends StatelessWidget {
  const _ChestPanel({required this.reveal, required this.full});

  final ChestRevealState reveal;
  final bool full;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final accent = reveal.isCosmetic
        ? AppColors.secondaryFixed
        : reveal.isShield
            ? AppColors.tertiary
            : AppColors.primary;
    final title = full ? l10n.chestTitleFull : l10n.chestTitleMini(reveal.done);
    final desc = full ? l10n.chestDescFull : l10n.chestDescMini;

    // Nama reward yang dimungkinkan: XP, freeze shield, atau nama kosmetik.
    final reward = reveal.isShield
        ? '${reveal.rewardEmoji} ${l10n.homeRevealShieldBody(reveal.shieldCount)}'
        : reveal.isCosmetic
            ? '${reveal.rewardEmoji} ${reveal.rewardName}'
            : '+${reveal.xpReward} XP';

    return GlassPanel(
      padding: const EdgeInsets.all(AppSpacing.xl),
      borderColor: accent.withValues(alpha: 0.5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            full ? l10n.chestBadgeFull : l10n.chestBadgeMini,
            style: AppText.labelCaps().copyWith(
              color: accent,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          TweenAnimationBuilder<double>(
            // Reduced motion: langsung skala penuh tanpa spring.
            tween: Tween(
                begin: MediaQuery.of(context).disableAnimations ? 1.0 : 0.6,
                end: 1.0),
            duration: MediaQuery.of(context).disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 700),
            curve: Curves.elasticOut,
            builder: (_, scale, child) =>
                Transform.scale(scale: scale, child: child),
            child: Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    accent.withValues(alpha: 0.9),
                    accent.withValues(alpha: 0.4),
                  ],
                ),
              ),
              child: Icon(AppIcons.cardGiftcard, color: AppColors.surface, size: 64),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Semantics(
            header: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: AppText.displayHero(26).copyWith(
                color: accent,
                shadows: isLightTheme
                    ? null
                    : [
                        Shadow(
                          color: accent.withValues(alpha: 0.7),
                          blurRadius: 18,
                        ),
                      ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            desc,
            textAlign: TextAlign.center,
            style: AppText.bodyMd()
                .copyWith(color: AppColors.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            reward,
            textAlign: TextAlign.center,
            style: AppText.headlineMd().copyWith(color: accent),
          ),
          const SizedBox(height: AppSpacing.lg),
          HeroButton(
            label: l10n.chestButton,
            trailingIcon: AppIcons.emojiEvents,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}
