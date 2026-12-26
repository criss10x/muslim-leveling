import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_leveling/services/sky_phase.dart';
import 'package:muslim_leveling/theme/app_theme.dart';
import 'package:muslim_leveling/widgets/tier_avatar.dart';

/// Rasio kontras WCAG 2.x.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// Judul rank (gradient inkPrimary → inkSecondary, teks besar) boleh turun
/// maksimal 0,3 dari kontras kartu solid hari ini. Tinta tier gelap (Mythic
/// Honor, Grandmaster, Epic) mepet 3:1, jadi langit apa pun yang lebih terang
/// dari kartu pasti menurunkannya sedikit. Keputusan user 2026-11-09 bersama
/// `AppSky.heroSkyAlpha = 0.80`.
const _tierTolerance = 0.3;

const _tiers = [
  'Warrior',
  'Elite',
  'Master',
  'Grandmaster',
  'Epic',
  'Legend',
  'Mythic',
  'Mythic Honor',
  'Mythic Glory',
  'Mythic Immortal',
];

void main() {
  tearDown(() => activeThemePreset = AppThemePreset.darkEmerald);

  for (final preset in const [
    AppThemePreset.darkEmerald,
    AppThemePreset.darkNightMosque,
  ]) {
    test('teks hero tetap terbaca di atas langit — ${preset.storageValue}', () {
      activeThemePreset = preset;
      final failures = <String>[];

      void check(String where, String name, Color ink, Color bg, double min) {
        final c = _contrast(ink, bg);
        if (c < min) {
          failures.add('$where $name ${c.toStringAsFixed(2)} < $min');
        }
      }

      for (final phase in SkyPhase.values) {
        final sky = skyPaletteFor(phase);
        final stops = {
          'top': sky.top,
          'mid': sky.mid,
          'horizon': sky.horizon,
          if (sky.glow != null) 'glow': sky.glow!,
        };
        stops.forEach((stopName, stop) {
          final where = '${phase.name}/$stopName';
          final base = Color.alphaBlend(
            AppColors.surfaceContainerLow.withValues(
              alpha: AppSky.heroSkyAlpha,
            ),
            stop,
          );
          check(where, 'onSurface', AppColors.onSurface, base, 4.5);
          check(where, 'onSurfaceVariant', AppColors.onSurfaceVariant, base, 4.5);
          check(where, 'primary', AppColors.primary, base, 4.5);
          for (final name in _tiers) {
            final tier = getTierVisualConfig(name);
            final inks = {
              'inkPrimary': tier.inkPrimary,
              'inkSecondary': tier.inkSecondary,
            };
            inks.forEach((label, ink) {
              // Tidak lebih buruk dari kartu solid hari ini. Tinta tier yang
              // sudah gagal sebelum ada langit (mis. Mythic Immortal #111827,
              // 1,01:1) bukan cakupan fitur ini — tapi langit tak boleh
              // memperburuknya. Keputusan user 2026-11-09.
              final today = _contrast(ink, AppColors.surfaceContainerLow);
              check(
                where,
                '$name.$label',
                ink,
                base,
                math.min(3.0, today) - _tierTolerance,
              );
            });
          }
          // Pojok kanan atas hero hampir tembus penuh (wash tier 14%).
          check('$where(raw)', 'onSurface', AppColors.onSurface, stop, 4.5);
          check(
            '$where(raw)',
            'onSurfaceVariant',
            AppColors.onSurfaceVariant,
            stop,
            4.5,
          );
          // Panggung Home menulis langsung di langit tanpa kartu: waktu (sian)
          // dan streak (emas) = teks, lingkaran titik sholat = grafis 3:1.
          check('$where(raw)', 'tertiary', AppColors.tertiary, stop, 4.5);
          check('$where(raw)', 'goldInk', AppColors.goldInk, stop, 4.5);
          check('$where(raw)', 'primary', AppColors.primary, stop, 3.0);
        });
      }

      expect(failures, isEmpty, reason: failures.join('\n'));
    });
  }

  for (final preset in AppThemePreset.values) {
    testWidgets('pilihan aktif, chip surat, modul terkunci terbaca — '
        '${preset.storageValue}', (tester) async {
      activeThemePreset = preset;
      final theme = preset.isLight ? AppTheme.light() : AppTheme.dark();
      expect(theme.textTheme.bodyMedium!.color, AppColors.onSurface);
      final chip = theme.chipTheme;
      // Emas hanya untuk hadiah: pilihan aktif tidak boleh jatuh ke default
      // Material (secondaryContainer = emas).
      expect(chip.secondarySelectedColor, AppColors.primary);
      for (final (name, ink, bg) in [
        (
          'pilihan aktif',
          chip.secondaryLabelStyle!.color!,
          chip.secondarySelectedColor!,
        ),
        (
          'chip Makkiyah',
          AppColors.onSurfaceVariant,
          AppColors.surfaceContainerHigh,
        ),
        (
          'chip Madaniyah dan modul terkunci',
          AppColors.onSurfaceVariant,
          AppColors.surfaceContainerLow,
        ),
      ]) {
        expect(_contrast(ink, bg), greaterThanOrEqualTo(4.5), reason: name);
      }
    });
  }
}
