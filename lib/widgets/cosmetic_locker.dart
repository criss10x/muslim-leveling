import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../services/cosmetic_catalog.dart';
import '../services/cosmetic_service.dart';
import '../services/game_service.dart';
import '../services/entitlement_service.dart';
import '../theme/app_icons.dart';
import '../l10n/app_localizations.dart';

/// Label slot dari ARB, bukan map const: nilai const tak bisa ikut locale.
String _slotLabel(AppL10n l10n, CosmeticSlot s) => switch (s) {
  CosmeticSlot.aura => l10n.lockerSlotAura,
  CosmeticSlot.title => l10n.lockerSlotTitle,
  // frame belum ditampilkan di locker (_visibleSlots) — kalau nanti
  // ditambahkan, ini yang harus diisi, bukan diam-diam tampil kosong.
  CosmeticSlot.frame => 'Frame',
};

const _slotIcons = {
  CosmeticSlot.aura: AppIcons.autoAwesome,
  CosmeticSlot.title: AppIcons.workspacePremiumOutlined,
};

const _visibleSlots = [CosmeticSlot.aura, CosmeticSlot.title];

class CosmeticLocker extends StatefulWidget {
  const CosmeticLocker({super.key});

  @override
  State<CosmeticLocker> createState() => _CosmeticLockerState();
}

class _CosmeticLockerState extends State<CosmeticLocker> {
  CosmeticSlot _slot = CosmeticSlot.aura;

  @override
  void initState() {
    super.initState();
    GameService.stateVersion.addListener(_rebuild);
  }

  @override
  void dispose() {
    GameService.stateVersion.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Future<void> _onTap(Cosmetic c) async {
    final equippedId = CosmeticService.resolveSlot(
      GameService.current,
      c.slot,
      isPro: true,
    );
    if (c.id == equippedId &&
        CosmeticService.isAllowed(GameService.current, c.id, isPro: true)) {
      await GameService.unequipCosmetic(c.slot);
      return;
    }
    await GameService.equipCosmetic(c.slot, c.id, isPro: true);
  }

  Color _rarityColor(CosmeticRarity rarity) => switch (rarity) {
    CosmeticRarity.normal => AppColors.onSurfaceVariant,
    CosmeticRarity.rare => AppColors.tertiary,
    CosmeticRarity.epic => const Color(0xFF7C3AED),
    CosmeticRarity.legendary => AppColors.goldInk,
    CosmeticRarity.proSignature => AppColors.primary,
  };

  Widget _previewGlyph(Cosmetic cosmetic, Color color) {
    if (cosmetic.slot != CosmeticSlot.aura) {
      return Text(cosmetic.emoji, style: const TextStyle(fontSize: 26));
    }
    final icon = switch (cosmetic.auraSpec?.effect) {
      AuraEffect.halo => AppIcons.brightness1Outlined,
      AuraEffect.crescent => AppIcons.darkModeOutlined,
      AuraEffect.drift => AppIcons.blurOnOutlined,
      AuraEffect.orbit => AppIcons.allInclusive,
      AuraEffect.goldOrbit => AppIcons.autoAwesome,
      null => AppIcons.doNotDisturbAltOutlined,
    };
    return Icon(icon, color: color, size: 28);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final isPro = EntitlementService.isPro;
    final state = GameService.current;
    final equippedId = CosmeticService.resolveSlot(state, _slot, isPro: isPro);
    final unlockedFree = CosmeticCatalog.bySlot(_slot)
        .where(
          (c) =>
              c.access == CosmeticAccess.free &&
              CosmeticService.isAllowed(state, c.id, isPro: isPro),
        )
        .toList();
    final hasEarnedFree = unlockedFree.any(
      (c) => !CosmeticCatalog.isDefault(c.id),
    );
    final items = CosmeticCatalog.bySlot(_slot)
        .where(
          (c) =>
              c.access == CosmeticAccess.pro ||
              CosmeticService.isAllowed(state, c.id, isPro: isPro),
        )
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: _visibleSlots.map((s) {
            final selected = s == _slot;
            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  right: s == _visibleSlots.last ? 0 : AppSpacing.sm,
                ),
                child: Semantics(
                  button: true,
                  selected: selected,
                  label: _slotLabel(l10n, s),
                  child: InkWell(
                    onTap: () => setState(() => _slot = s),
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 44),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected
                            ? AppColors.surfaceContainerHigh
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(
                          color: selected
                              ? AppColors.primary
                              : AppColors.outlineVariant,
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            _slotIcons[s],
                            size: 14,
                            color: selected
                                ? AppColors.primary
                                : AppColors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _slotLabel(l10n, s),
                            style: AppText.labelCapsSm().copyWith(
                              color: selected
                                  ? AppColors.primary
                                  : AppColors.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              l10n.lockerCapsCollection,
              style: AppText.labelCapsSm().copyWith(color: AppColors.onSurface),
            ),
            Text(
              l10n.lockerUnlockedCount(unlockedFree.length),
              style: AppText.labelCapsSm().copyWith(
                color: AppColors.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: AppSpacing.sm,
          crossAxisSpacing: AppSpacing.sm,
          childAspectRatio: 0.72,
          children: items.map((c) {
            final allowed = CosmeticService.isAllowed(
              state,
              c.id,
              isPro: isPro,
            );
            final locked = c.access == CosmeticAccess.pro && !isPro;
            final owned = allowed || CosmeticCatalog.isDefault(c.id);
            final selected = c.id == equippedId;
            final stateLabel = selected
                ? l10n.clCapsEquipped
                : locked
                ? l10n.clCapsProSignature
                : null;
            final rarityColor = _rarityColor(c.rarity);

            return Semantics(
              button: true,
              selected: selected,
              label:
                  '${c.name}, ${selected
                      ? l10n.clSemEquipped
                      : locked
                      ? l10n.clProLocked
                      : l10n.clSemAvailable}',
              child: InkWell(
                onTap: () => _onTap(c),
                borderRadius: BorderRadius.circular(AppRadius.lg),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 112),
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: locked
                        ? AppColors.goldInk.withValues(alpha: 0.08)
                        : AppColors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(
                      color: selected
                          ? AppColors.primary
                          : locked
                          ? AppColors.goldInk
                          : AppColors.outlineVariant,
                      width: selected ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _previewGlyph(
                        c,
                        locked ? AppColors.goldInk : rarityColor,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        c.name,
                        style: AppText.bodySm().copyWith(
                          color: owned
                              ? AppColors.onSurface
                              : AppColors.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        c.rarity.label,
                        style: AppText.labelCapsSm().copyWith(
                          color: rarityColor,
                          letterSpacing: 0.6,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (stateLabel != null) ...[
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            stateLabel,
                            style: AppText.labelCapsSm().copyWith(
                              color: locked
                                  ? AppColors.goldInk
                                  : AppColors.primary,
                              letterSpacing: 0,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        if (!hasEarnedFree) ...[
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.28),
              ),
            ),
            child: Row(
              children: [
                Icon(AppIcons.autoAwesome, color: AppColors.primary, size: 18),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    AppL10n.of(context).clCompleteQuest,
                    style: AppText.bodyMd().copyWith(
                      color: AppColors.onSurfaceVariant,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
