# Langit Waktu Sholat Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Background di belakang semua tab (tema gelap) berganti mengikuti 6 fase waktu sholat, dengan crossfade, dan kartu hero Home tembus supaya langit terlihat.

**Architecture:** Fungsi murni `skyPhaseAt(Timings, 'HH:mm')` menentukan fase; token warna per fase hidup di `app_theme.dart`. `AmbientBackground` (satu lapis latar yang sudah ada di belakang semua tab) mengganti gradient radialnya dengan `_SkyLayer` per fase di dalam `AnimatedSwitcher`, dan menghitung ulang fase tiap menit, saat app resumed, dan saat `GameService.stateVersion` berubah. Kartu hero memakai dasar semi-transparan; nilai alpha dikunci oleh tes kontras.

**Tech Stack:** Flutter (Dart ^3.12.2), `flutter_test`. Tanpa dependency baru.

**Spec:** `docs/superpowers/specs/2026-11-09-langit-waktu-sholat-design.md`

## Global Constraints

- Nol dependency baru di `pubspec.yaml`.
- Hanya preset gelap (`darkEmerald`, `darkNightMosque`) yang mendapat langit. Cabang `isLightTheme` di `AmbientBackground` dan tampilan hero tema terang tidak berubah.
- Semua warna baru masuk sebagai token di `lib/theme/app_theme.dart`. Tidak ada hex di layar.
- Tanpa `BackdropFilter`.
- Langit hanya mengisi 0–50% tinggi layar; gradient memudar ke `AppColors.background` di 50%.
- Crossfade 1200 ms `Curves.easeOut`; kalau `MediaQuery.disableAnimations` true, ganti fase tanpa animasi.
- `setState` untuk fase hanya dipanggil kalau fase benar-benar berubah.
- Komentar penyederhanaan memakai pola `ponytail: <yang dilewati>, <kapan ditambah>` (AGENTS.md).
- Commit style repo: `type(scope): apa yang berubah` dalam Bahasa Indonesia, diakhiri `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Gate sebelum tiap commit: `flutter analyze` → `No issues found!`, dan tes task tersebut hijau.

## Prasyarat

- Flutter SDK harus ada di PATH (`flutter --version`). Saat rencana ini ditulis, `flutter` belum ada di PATH mesin ini.
- Golden hanya di-regenerate di Ubuntu lewat workflow `flutter.yml` input `update_goldens` (lihat Task 4).

## File Structure

| File | Aksi | Tanggung jawab |
|---|---|---|
| `lib/theme/app_theme.dart` | Modify | `SkyPalette` + `AppSky` (6 palet + `heroSkyAlpha`) |
| `lib/services/sky_phase.dart` | Create | `enum SkyPhase`, `skyPhaseAt`, `skyPaletteFor` |
| `lib/widgets/common.dart` | Modify | `AmbientBackground` memakai langit; `_SkyLayer`, `_StarPainter` |
| `lib/screens/home_tab.dart` | Modify | `_heroRank`: dasar tembus di tema gelap, tanpa `boxShadow` |
| `test/sky_phase_test.dart` | Create | Batas fase + palet |
| `test/sky_contrast_test.dart` | Create | Kontras teks hero di atas tiap stop langit |
| `test/ambient_background_test.dart` | Create | Fase dirender, crossfade, timer, reduce motion, tema terang, dispose |
| `test/home_hero_hybrid_test.dart` | Modify | Asersi hero tema gelap |
| `test/goldens/home_hero_*.png` | Regenerate | Golden hero tema gelap (via CI Ubuntu) |
| `DESIGN.md` | Modify | The Langit Waktu Rule + Overview + Layout |
| `CHANGELOG.md` | Modify | Entri `[Unreleased]` |

---

### Task 0: Baseline tes

Repo punya tes lama yang sudah merah (komentar di `.github/workflows/flutter.yml`: "selama 5 test lama masih merah"), dan golden gagal di Windows karena rendering font. Catat baseline supaya di akhir bisa dibuktikan tidak ada kegagalan baru.

- [ ] **Step 1: Pastikan Flutter tersedia**

Run: `flutter --version`
Expected: versi Flutter tercetak. Kalau `command not found`, berhenti dan minta user memasang/menambahkan Flutter ke PATH.

- [ ] **Step 2: Ambil dependency dan analyze**

Run: `flutter pub get && flutter analyze`
Expected: `No issues found!`

- [ ] **Step 3: Catat kegagalan baseline**

Run: `flutter test --reporter expanded 2>&1 | tee "$TEMP/baseline-tests.txt" | tail -5`
Lalu (buang prefix `00:05 +10 -1: ` supaya bisa dibandingkan antar-run): `grep -E "\[E\]$" "$TEMP/baseline-tests.txt" | sed -E 's/^[0-9]+:[0-9]+ [^:]*: //' | sort -u > "$TEMP/baseline-failures.txt"`
Expected: file berisi daftar tes yang sudah gagal sebelum perubahan apa pun. Tidak ada commit di task ini.

---

### Task 1: Fase langit + token palet

**Files:**
- Modify: `lib/theme/app_theme.dart` (sisipkan setelah blok `class AppShadow { ... }`)
- Create: `lib/services/sky_phase.dart`
- Test: `test/sky_phase_test.dart`

**Interfaces:**
- Consumes: `Timings` dan `GameService.isBefore(String a, String b)` dari `lib/services/game_service.dart`.
- Produces:
  - `class SkyPalette { final Color top, mid, horizon; final Color? glow; final Alignment glowCenter; final bool stars; }`
  - `class AppSky { static const double heroSkyAlpha; static const SkyPalette subuh, dhuha, dzuhur, ashar, maghrib, isya; }`
  - `enum SkyPhase { subuh, dhuha, dzuhur, ashar, maghrib, isya }`
  - `SkyPhase skyPhaseAt(Timings t, String hhmm)`
  - `SkyPalette skyPaletteFor(SkyPhase phase)`

- [ ] **Step 1: Tulis tes yang gagal**

Create `test/sky_phase_test.dart`:

```dart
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

  test('tiap fase punya palet sendiri; hanya isya berbintang', () {
    for (final p in SkyPhase.values) {
      expect(skyPaletteFor(p).stars, p == SkyPhase.isya, reason: p.name);
    }
    expect(skyPaletteFor(SkyPhase.dhuha), same(AppSky.dhuha));
    expect(skyPaletteFor(SkyPhase.maghrib), same(AppSky.maghrib));
  });
}
```

- [ ] **Step 2: Jalankan, pastikan gagal**

Run: `flutter test test/sky_phase_test.dart`
Expected: FAIL, compile error `Target of URI doesn't exist: 'package:muslim_leveling/services/sky_phase.dart'`.

- [ ] **Step 3: Tambah token palet di `lib/theme/app_theme.dart`**

Sisipkan tepat setelah penutup `class AppShadow { ... }`:

```dart
/// Langit waktu sholat — HANYA tema gelap. Lihat The Langit Waktu Rule di
/// DESIGN.md: langit = informasi waktu, bukan hiasan, bukan hadiah.
/// Gradient vertikal top → mid → horizon lalu memudar ke
/// `AppColors.background` di 50% tinggi layar.
class SkyPalette {
  final Color top;
  final Color mid;
  final Color horizon;

  /// Cahaya matahari; `null` = fase tanpa cahaya.
  final Color? glow;
  final Alignment glowCenter;

  /// Bintang statis (Isya saja).
  final bool stars;

  const SkyPalette({
    required this.top,
    required this.mid,
    required this.horizon,
    this.glow,
    this.glowCenter = Alignment.topCenter,
    this.stars = false,
  });
}

class AppSky {
  /// Opasitas dasar kartu hero Home di tema gelap supaya langit tembus.
  /// Dikunci oleh test/sky_contrast_test.dart — jangan ubah tanpa tes itu.
  static const heroSkyAlpha = 0.72;

  static const subuh = SkyPalette(
    top: Color(0xFF080C26),
    mid: Color(0xFF13214A),
    horizon: Color(0xFF1C4659),
  );
  // Matahari rendah di timur.
  static const dhuha = SkyPalette(
    top: Color(0xFF0B2742),
    mid: Color(0xFF0F3956),
    horizon: Color(0xFF06141F),
    glow: Color(0xFF4A3826),
    glowCenter: Alignment(-0.76, -0.32),
  );
  // Matahari di atas.
  static const dzuhur = SkyPalette(
    top: Color(0xFF0E3550),
    mid: Color(0xFF0A2438),
    horizon: Color(0xFF04101A),
    glow: Color(0xFF21607C),
    glowCenter: Alignment(0, -1.2),
  );
  // Matahari rendah di barat. Oker redup — JANGAN digeser ke Emas Pahala.
  static const ashar = SkyPalette(
    top: Color(0xFF1B222D),
    mid: Color(0xFF2A2519),
    horizon: Color(0xFF110E08),
    glow: Color(0xFF4D3417),
    glowCenter: Alignment(0.76, -0.36),
  );
  // Bara gelap di ufuk — JANGAN digeser ke warna error.
  static const maghrib = SkyPalette(
    top: Color(0xFF170F30),
    mid: Color(0xFF3A1730),
    horizon: Color(0xFF672A22),
  );
  static const isya = SkyPalette(
    top: Color(0xFF060A1A),
    mid: Color(0xFF03060F),
    horizon: Color(0xFF03060F),
    stars: true,
  );
}
```

- [ ] **Step 4: Buat `lib/services/sky_phase.dart`**

```dart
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
```

- [ ] **Step 5: Jalankan tes, pastikan lulus**

Run: `flutter test test/sky_phase_test.dart`
Expected: `All tests passed!`

- [ ] **Step 6: Analyze**

Run: `flutter analyze`
Expected: `No issues found!`

- [ ] **Step 7: Commit**

```bash
git add lib/theme/app_theme.dart lib/services/sky_phase.dart test/sky_phase_test.dart
git commit -m "feat(langit): fase langit waktu sholat + token palet

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Tes kontras hero di atas langit

**Files:**
- Test: `test/sky_contrast_test.dart`
- Modify (hanya kalau tes merah atau saat menyetel): `lib/theme/app_theme.dart` (`AppSky.heroSkyAlpha` dan/atau stop palet)

**Interfaces:**
- Consumes: `SkyPhase`, `skyPaletteFor`, `AppSky.heroSkyAlpha` (Task 1); `getTierVisualConfig(String)` dengan `inkPrimary`/`inkSecondary` dari `lib/widgets/tier_avatar.dart`; `activeThemePreset` setter dari `app_theme.dart`.
- Produces: nilai final `AppSky.heroSkyAlpha` yang dipakai Task 4.

Warna teks yang benar-benar dirender hero (`home_tab.dart` `_heroRank`): `onSurfaceVariant` (sapaan, `labelCaps`), `onSurface` (`headlineMd`, `labelCaps`), `primary` (`bodyMd` readout XP), dan gradient `inkPrimary → inkSecondary` tier (judul rank `headlineMd`, teks besar). Sapaan memakai lebar penuh kartu sampai ke pojok kanan atas, tempat wash tier hanya 14% alpha — jadi sapaan juga dicek terhadap stop langit mentah.

- [ ] **Step 1: Tulis tes**

Create `test/sky_contrast_test.dart`:

```dart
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
        });
      }

      expect(failures, isEmpty, reason: failures.join('\n'));
    });
  }
}
```

- [ ] **Step 2: Jalankan**

Run: `flutter test test/sky_contrast_test.dart`
Expected: PASS.

**Hasil yang sudah diputuskan (2026-11-09, dihitung ulang tanpa Flutter):** `AppSky.heroSkyAlpha = 0.80`, glow Dzuhur digelapkan 15% dari `#21607C` menjadi `#1C5269`, toleransi tinta tier 0,3. Dengan nilai ini semua cek lulus (penurunan terburuk tinta tier 0,29). Step 3 dan 4 di bawah tidak dijalankan lagi; nilai di atas yang dipakai.

- [ ] **Step 3: Kalau merah, setel sampai hijau**

Baca pesan `reason`. Aturannya:
- Kegagalan pada `base` (bukan `raw`): naikkan `AppSky.heroSkyAlpha` per langkah `0.04`, jalankan ulang Step 2, ulangi.
- Kegagalan `raw`: gelapkan stop yang disebut (contoh `maghrib/horizon`) dengan menurunkan tiap kanal RGB ±10%, tetap di keluarga hue yang sama. Ashar tidak boleh mendekati emas, maghrib tidak boleh mendekati merah error.

- [ ] **Step 4: Cari alpha terkecil yang masih lulus**

Spec: nilai final = nilai terkecil yang lolos. Turunkan `AppSky.heroSkyAlpha` per `0.04` dan jalankan Step 2 tiap kali. Berhenti di kegagalan pertama dan pakai nilai sebelumnya. Jangan turun di bawah `0.60`.
`ponytail: lantai 0.60 adalah batas visual (hero harus tetap terbaca sebagai kartu), bukan batas kontras; turunkan hanya setelah cek di HP.` — tulis komentar ini di atas konstanta kalau lantai tercapai.

- [ ] **Step 5: Analyze**

Run: `flutter analyze`
Expected: `No issues found!`

- [ ] **Step 6: Commit**

```bash
git add test/sky_contrast_test.dart lib/theme/app_theme.dart
git commit -m "test(langit): kunci kontras teks hero di atas tiap stop langit

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: `AmbientBackground` memakai langit

**Files:**
- Modify: `lib/widgets/common.dart` (`AmbientBackground`, `_AmbientBackgroundState`, sekitar baris 592–688; import di baris 1–7)
- Test: `test/ambient_background_test.dart`

**Interfaces:**
- Consumes: `SkyPhase`, `skyPhaseAt`, `skyPaletteFor` (Task 1); `GameService.current.timings`, `GameService.nowHHmm()`, `GameService.setTestNow(String?)`, `GameService.clearTestNow()`, `GameService.resetForTest()`, `GameService.stateVersion` (`ValueNotifier<int>`).
- Produces: tiap lapisan langit punya key `ValueKey<SkyPhase>(phase)` — dipakai tes untuk menemukan fase yang sedang dirender.

- [ ] **Step 1: Tulis tes yang gagal**

Create `test/ambient_background_test.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muslim_leveling/services/game_service.dart';
import 'package:muslim_leveling/services/sky_phase.dart';
import 'package:muslim_leveling/theme/app_theme.dart';
import 'package:muslim_leveling/widgets/common.dart';
import 'helpers/app_wrap.dart';

Finder _sky(SkyPhase p) => find.byKey(ValueKey<SkyPhase>(p));

void main() {
  setUp(() {
    activeThemePreset = AppThemePreset.darkEmerald;
    GameService.resetForTest(); // Timings() default
  });
  tearDown(() {
    GameService.clearTestNow();
    activeThemePreset = AppThemePreset.darkEmerald;
  });

  Future<void> pumpBg(WidgetTester tester, {bool reduceMotion = false}) async {
    await tester.pumpWidget(
      appWrap(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: reduceMotion,
            ),
            child: const AmbientBackground(child: SizedBox.expand()),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('18:00 merender langit maghrib', (tester) async {
    GameService.setTestNow('18:00');
    await pumpBg(tester);
    expect(_sky(SkyPhase.maghrib), findsOneWidget);
    expect(_sky(SkyPhase.isya), findsNothing);
  });

  testWidgets('07:00 merender langit dhuha', (tester) async {
    GameService.setTestNow('07:00');
    await pumpBg(tester);
    expect(_sky(SkyPhase.dhuha), findsOneWidget);
  });

  testWidgets('stateVersion berubah: crossfade lalu fase baru', (tester) async {
    GameService.setTestNow('17:54');
    await pumpBg(tester);
    expect(_sky(SkyPhase.ashar), findsOneWidget);

    GameService.setTestNow('17:55');
    GameService.stateVersion.value++;
    await tester.pump();
    // Di tengah crossfade dua lapisan hidup bersamaan.
    expect(_sky(SkyPhase.ashar), findsOneWidget);
    expect(_sky(SkyPhase.maghrib), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1300));
    expect(_sky(SkyPhase.ashar), findsNothing);
    expect(_sky(SkyPhase.maghrib), findsOneWidget);
  });

  testWidgets('timer per menit mengganti fase tanpa event lain', (
    tester,
  ) async {
    GameService.setTestNow('12:00');
    await pumpBg(tester);
    expect(_sky(SkyPhase.dhuha), findsOneWidget);

    GameService.setTestNow('12:01');
    await tester.pump(const Duration(minutes: 1));
    await tester.pump(const Duration(milliseconds: 1300));
    expect(_sky(SkyPhase.dzuhur), findsOneWidget);
    expect(_sky(SkyPhase.dhuha), findsNothing);
  });

  testWidgets('kurangi animasi: fase ganti tanpa crossfade', (tester) async {
    GameService.setTestNow('17:54');
    await pumpBg(tester, reduceMotion: true);

    GameService.setTestNow('17:55');
    GameService.stateVersion.value++;
    await tester.pump();
    expect(_sky(SkyPhase.ashar), findsNothing);
    expect(_sky(SkyPhase.maghrib), findsOneWidget);
  });

  testWidgets('isya berbintang, maghrib tidak', (tester) async {
    GameService.setTestNow('20:00');
    await pumpBg(tester);
    expect(
      find.descendant(of: _sky(SkyPhase.isya), matching: find.byType(CustomPaint)),
      findsOneWidget,
    );

    GameService.setTestNow('18:00');
    GameService.stateVersion.value++;
    await tester.pump(const Duration(milliseconds: 1300));
    expect(
      find.descendant(
        of: _sky(SkyPhase.maghrib),
        matching: find.byType(CustomPaint),
      ),
      findsNothing,
    );
  });

  testWidgets('tema terang tidak merender langit', (tester) async {
    activeThemePreset = AppThemePreset.lightEmerald;
    GameService.setTestNow('18:00');
    await pumpBg(tester);
    for (final p in SkyPhase.values) {
      expect(_sky(p), findsNothing, reason: p.name);
    }
  });

  testWidgets('dispose melepas timer dan listener', (tester) async {
    GameService.setTestNow('18:00');
    await pumpBg(tester);
    await tester.pumpWidget(const SizedBox());

    GameService.stateVersion.value++;
    await tester.pump(const Duration(minutes: 2));
    expect(tester.takeException(), isNull);
  });
}
```

- [ ] **Step 2: Jalankan, pastikan gagal**

Run: `flutter test test/ambient_background_test.dart`
Expected: FAIL — `Expected: exactly one matching candidate` pada `_sky(SkyPhase.maghrib)` (lapisan langit belum ada). Tes `tema terang` dan `dispose` boleh sudah lulus.

- [ ] **Step 3: Tambah import di `lib/widgets/common.dart`**

Di blok import paling atas, tambahkan:

```dart
import 'dart:async';
```

dan setelah `import '../services/theme_service.dart';`:

```dart
import '../services/game_service.dart';
import '../services/sky_phase.dart';
```

- [ ] **Step 4: Ganti `AmbientBackground` dan state-nya**

Ganti seluruh blok dari `/// Reusable background — subtle dark gradient + small floating fireflies.` sampai penutup `_AmbientBackgroundState` (tepat sebelum `class _Firefly {`) dengan:

```dart
/// Latar bersama semua tab. Tema gelap: langit waktu sholat (6 fase, lihat
/// `sky_phase.dart`) + kunang-kunang. Tema terang: kanvas polos.
class AmbientBackground extends StatefulWidget {
  final Widget child;
  const AmbientBackground({super.key, required this.child});

  @override
  State<AmbientBackground> createState() => _AmbientBackgroundState();
}

class _AmbientBackgroundState extends State<AmbientBackground>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _fireflyController;
  late SkyPhase _phase;
  Timer? _phaseTimer;

  // ponytail: 8 small fireflies, cheap CustomPainter animation
  final List<_Firefly> _fireflies = List.generate(
    8,
    (i) => _Firefly(
      phase: i * 0.6,
      speed: 0.25 + (i % 3) * 0.08,
      color: i.isEven ? AppColors.primary : AppColors.tertiary,
    ),
  );

  @override
  void initState() {
    super.initState();
    _fireflyController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    );
    // Light mode paints a static canvas — don't burn a 12s ticker for
    // fireflies that never get drawn.
    if (!isLightTheme) _fireflyController.repeat();
    themeNotifier.addListener(_onThemeChange);

    _phase = _currentPhase();
    // ponytail: cek tiap menit, bukan Timer tepat di batas fase berikutnya —
    // telat maksimal 59 detik, tanpa hitung jadwal ulang. Ganti kalau perlu presisi detik.
    _phaseTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _refreshPhase(),
    );
    // Ganti kota → fetch jadwal → GameService.setTimings → _save → stateVersion++.
    GameService.stateVersion.addListener(_refreshPhase);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _phaseTimer?.cancel();
    GameService.stateVersion.removeListener(_refreshPhase);
    WidgetsBinding.instance.removeObserver(this);
    themeNotifier.removeListener(_onThemeChange);
    _fireflyController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshPhase();
  }

  SkyPhase _currentPhase() =>
      skyPhaseAt(GameService.current.timings, GameService.nowHHmm());

  void _refreshPhase() {
    final next = _currentPhase();
    if (next != _phase && mounted) setState(() => _phase = next);
  }

  void _onThemeChange() {
    if (isLightTheme) {
      if (_fireflyController.isAnimating) _fireflyController.stop();
    } else if (!_fireflyController.isAnimating) {
      _fireflyController.repeat();
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // Light mode: calm, clean canvas. The firefly + sky motif is a
    // dark-only night effect; on a light surface it reads as smudges.
    if (isLightTheme) {
      return Stack(
        children: [
          Positioned.fill(child: ColoredBox(color: AppColors.background)),
          widget.child,
        ],
      );
    }
    final sky = _SkyLayer(
      key: ValueKey<SkyPhase>(_phase),
      palette: skyPaletteFor(_phase),
      canvas: AppColors.background,
    );
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Stack(
      children: [
        Positioned.fill(
          // Kunang-kunang repaint tiap frame; langit jangan ikut.
          child: RepaintBoundary(
            child: reduceMotion
                ? sky
                : AnimatedSwitcher(
                    duration: const Duration(milliseconds: 1200),
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeOut,
                    child: sky,
                  ),
          ),
        ),
        AnimatedBuilder(
          animation: _fireflyController,
          builder: (_, __) => CustomPaint(
            painter: _FireflyPainter(
              fireflies: _fireflies,
              time: _fireflyController.value,
            ),
            size: Size.infinite,
          ),
        ),
        widget.child,
      ],
    );
  }
}

/// Langit satu fase: gradient vertikal 0–50% tinggi layar lalu kanvas,
/// cahaya matahari opsional, bintang Isya. Statis.
class _SkyLayer extends StatelessWidget {
  final SkyPalette palette;
  final Color canvas;
  const _SkyLayer({super.key, required this.palette, required this.canvas});

  @override
  Widget build(BuildContext context) {
    final glow = palette.glow;
    return SizedBox.expand(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [palette.top, palette.mid, palette.horizon, canvas],
            stops: const [0.0, 0.2, 0.33, 0.5],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (glow != null)
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: palette.glowCenter,
                    radius: 0.45,
                    colors: [glow, glow.withValues(alpha: 0)],
                  ),
                ),
              ),
            if (palette.stars) const CustomPaint(painter: _StarPainter()),
          ],
        ),
      ),
    );
  }
}

/// 12 bintang statis di 0–40% tinggi layar. Seed tetap → posisi sama tiap
/// paint; tidak dianimasikan.
class _StarPainter extends CustomPainter {
  const _StarPainter();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rng = math.Random(7);
    final paint = Paint();
    for (var i = 0; i < 12; i++) {
      final offset = Offset(
        rng.nextDouble() * size.width,
        rng.nextDouble() * size.height * 0.4,
      );
      paint.color = AppColors.onSurface.withValues(
        alpha: 0.35 + rng.nextDouble() * 0.35,
      );
      canvas.drawCircle(offset, rng.nextDouble() < 0.25 ? 1.2 : 0.8, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _StarPainter oldDelegate) => false;
}
```

Catatan: gradient radial lama (`AppColors.surfaceContainer` alpha 0.5 dari kiri atas) sengaja dihapus — langit menggantikannya.

- [ ] **Step 5: Jalankan tes, pastikan lulus**

Run: `flutter test test/ambient_background_test.dart`
Expected: `All tests passed!`

- [ ] **Step 6: Jalankan tes yang merender `AmbientBackground`**

Run: `flutter test test/dashboard_shell_test.dart test/nav_labels_l10n_test.dart test/theme_switch_repro_test.dart test/qibla_header_layout_test.dart test/qibla_skin_picker_test.dart test/tab_bottom_inset_test.dart test/pushed_screen_inset_test.dart test/widget_test.dart`
Expected: tidak ada kegagalan yang tidak tercantum di `$TEMP/baseline-failures.txt`. Kalau ada error `A Timer is still pending`, berarti timer tidak dibatalkan di `dispose` — perbaiki, jangan dibungkam.

- [ ] **Step 7: Analyze**

Run: `flutter analyze`
Expected: `No issues found!`

- [ ] **Step 8: Commit**

```bash
git add lib/widgets/common.dart test/ambient_background_test.dart
git commit -m "feat(langit): latar tab berganti mengikuti waktu sholat

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Kartu hero Home tembus langit

**Files:**
- Modify: `lib/screens/home_tab.dart` (`_heroRank`, sekitar baris 522–575)
- Modify: `test/home_hero_hybrid_test.dart` (tes `'Home hero adds one restrained rank glow in dark mode'`)
- Regenerate: golden dari `test/home_hero_preview_test.dart` (di `test/goldens/`)

**Interfaces:**
- Consumes: `AppSky.heroSkyAlpha` (nilai final dari Task 2).
- Produces: —

- [ ] **Step 1: Ubah tes hero tema gelap (gagal dulu)**

Di `test/home_hero_hybrid_test.dart`, ganti judul dan isi awal tes `'Home hero adds one restrained rank glow in dark mode'`:

```dart
  testWidgets('Home hero lets the prayer sky through in dark mode', (
    tester,
  ) async {
    await pumpHero(tester, preset: AppThemePreset.darkEmerald);

    final card = tester.widget<Container>(
      find.byKey(const Key('home-hero-card')),
    );
    final decoration = card.decoration! as BoxDecoration;
    final background = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byKey(const Key('home-hero-card')),
        matching: find.byWidgetPredicate((widget) {
          if (widget is! DecoratedBox || widget.decoration is! BoxDecoration) {
            return false;
          }
          final decoration = widget.decoration as BoxDecoration;
          return decoration.gradient is RadialGradient &&
              decoration.border != null;
        }),
      ),
    );
    final backgroundGradient =
        (background.decoration as BoxDecoration).gradient! as RadialGradient;
```

Lalu, masih di tes itu, ganti baris `expect(decoration.boxShadow, hasLength(1));` dengan:

```dart
    // Kartu tembus: glow di bawahnya akan terlihat sebagai kabut hijau di
    // dalam kartu, jadi dihapus. Pemisahan dibawa border + langit.
    expect(decoration.boxShadow, isNull);
    expect(
      backgroundGradient.colors.last,
      AppColors.surfaceContainerLow.withValues(alpha: AppSky.heroSkyAlpha),
    );
```

Sisa asersi tes itu (pattern, medallion, progress fill) tidak diubah.

- [ ] **Step 2: Jalankan, pastikan gagal**

Run: `flutter test test/home_hero_hybrid_test.dart`
Expected: FAIL di tes dark — `Expected: null  Actual: [BoxShadow(...)]`. Tes light dan Mushaf tetap PASS.

- [ ] **Step 3: Ubah `_heroRank`**

Di `lib/screens/home_tab.dart`, dalam `_heroRank`, setelah baris `final heroWash = light ? AppColors.primaryContainer : tier.inkPrimary;` tambahkan:

```dart
    // Tema gelap: dasar hero tembus supaya langit waktu sholat terlihat
    // (The Langit Waktu Rule). Alpha dikunci test/sky_contrast_test.dart.
    final heroBase = light
        ? AppColors.surfaceContainerLow
        : AppColors.surfaceContainerLow.withValues(alpha: AppSky.heroSkyAlpha);
```

Ganti dekorasi `Container` terluar:

```dart
    return Container(
      key: const Key('home-hero-card'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        boxShadow: light
            ? null
            : [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.22),
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ],
      ),
```

menjadi:

```dart
    return Container(
      key: const Key('home-hero-card'),
      // Tanpa boxShadow: kartu tembus di tema gelap, glow emerald di bawahnya
      // akan terlihat sebagai kabut hijau di dalam kartu.
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
```

Lalu di `DecoratedBox` latar (yang punya `RadialGradient` dan `border`), ganti:

```dart
                    color: AppColors.surfaceContainerLow,
                    gradient: RadialGradient(
                      center: Alignment.topRight,
                      radius: 1.4,
                      colors: [
                        heroWash.withValues(alpha: light ? 0.62 : 0.14),
                        AppColors.surfaceContainerLow,
                      ],
                    ),
```

menjadi:

```dart
                    color: heroBase,
                    gradient: RadialGradient(
                      center: Alignment.topRight,
                      radius: 1.4,
                      colors: [
                        heroWash.withValues(alpha: light ? 0.62 : 0.14),
                        heroBase,
                      ],
                    ),
```

- [ ] **Step 4: Jalankan tes hero, pastikan lulus**

Run: `flutter test test/home_hero_hybrid_test.dart`
Expected: `All tests passed!`

- [ ] **Step 5: Jalankan tes Home lain**

Run: `flutter test test/home_light_theme_test.dart test/home_xp_progress_animation_test.dart test/home_locale_test.dart test/home_quick_actions_test.dart test/home_bonus_quest_collapse_test.dart test/home_quick_rekomendasi_test.dart`
Expected: tidak ada kegagalan di luar `$TEMP/baseline-failures.txt`.

- [ ] **Step 6: Analyze lalu commit kode (golden belum)**

Run: `flutter analyze`
Expected: `No issues found!`

```bash
git add lib/screens/home_tab.dart test/home_hero_hybrid_test.dart
git commit -m "feat(home): kartu hero tembus langit waktu sholat di tema gelap

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

- [ ] **Step 7: Regenerate golden hero di Ubuntu**

`test/home_hero_preview_test.dart` memotret hero tema gelap; dasar tembus di atas kanvas hitam mengubah PNG-nya. Golden hanya boleh di-regenerate di Ubuntu (README). Ini butuh push branch ke GitHub — **minta izin user dulu**.

```bash
git push -u origin HEAD
```

```bash
gh workflow run flutter.yml --ref "$(git branch --show-current)" -f update_goldens=true
```

Tunggu run selesai, lalu unduh artifact-nya:

```bash
RUN_ID=$(gh run list --workflow flutter.yml --limit 1 --json databaseId -q '.[0].databaseId')
gh run watch "$RUN_ID" --exit-status
gh run download "$RUN_ID" -n goldens -D "$TEMP/goldens-new"
```

Salin HANYA PNG hero yang berubah ke `test/goldens/`, cek dengan `git diff --stat test/goldens`, buka PNG-nya untuk dilihat, lalu:

```bash
git add test/goldens/home_hero_*.png
git commit -m "test(golden): regenerate golden hero untuk dasar tembus langit

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

Kalau artifact juga membawa PNG lain yang berubah, jangan ikut di-commit — laporkan ke user.

---

### Task 5: DESIGN.md, CHANGELOG, verifikasi akhir

**Files:**
- Modify: `DESIGN.md`
- Modify: `CHANGELOG.md`

**Interfaces:** —

- [ ] **Step 1: Tambah aturan di `DESIGN.md`**

Di bagian `## Colors` → `### Named Rules`, setelah paragraf `**The Alpha Sebelum Kontras Rule.** ...`, tambahkan:

```markdown
**The Langit Waktu Rule.** Langit di latar adalah informasi waktu, bukan hiasan dan bukan hadiah. Enam fase (Subuh, Dhuha, Dzuhur, Ashar, Maghrib, Isya) mengikuti jadwal sholat kota aktif dan berganti dengan crossfade. Langit hanya mengisi setengah atas layar; setengah bawah tetap kanvas. Ashar memakai oker redup dan tidak boleh menyerupai Emas Pahala. Maghrib memakai bara gelap dan tidak boleh menyerupai warna error. Hanya tema gelap yang punya langit. Token: `AppSky` di `app_theme.dart`.
```

- [ ] **Step 2: Perbarui Overview dan Layout di `DESIGN.md`**

Di `## Overview`, ganti kalimat:

```markdown
Kunang-kunang jade dan sian yang naik
perlahan di latar adalah satu-satunya kehidupan yang tidak membawa informasi — dan itu memang
sengaja, itu suasana malamnya.
```

menjadi:

```markdown
Di setengah atas layar, langit berganti mengikuti waktu sholat —
indigo fajar, biru pagi, oker ashar, bara maghrib, malam berbintang — sehingga latar pun
memberi tahu waktu. Kunang-kunang jade dan sian yang naik perlahan di latar adalah
satu-satunya kehidupan yang tidak membawa informasi — dan itu memang sengaja, itu suasana malamnya.
```

Di `## Layout`, ganti `satu lapis latar (AmbientBackground) yang tetap di belakang semua tab.` menjadi `satu lapis latar (AmbientBackground) yang tetap di belakang semua tab; di tema gelap lapisan ini memuat langit waktu sholat.`

- [ ] **Step 3: Tambah entri `CHANGELOG.md`**

Tepat di bawah `All notable user-facing changes. Newest first.`, sisipkan:

```markdown
## [Unreleased]

### Added
- Latar di belakang semua tab (tema gelap) kini mengikuti waktu sholat: indigo
  saat Subuh, biru pagi saat Dhuha (terbit sampai Dzuhur), langit tinggi saat
  Dzuhur, oker redup saat Ashar, bara di ufuk saat Maghrib, dan malam
  berbintang dari Isya sampai Subuh. Berganti pelan saat masuk waktu baru, dan
  langsung kalau "kurangi animasi" aktif di HP.

### Changed
- Kartu hero di Home (tema gelap) sedikit tembus supaya langit waktu sholat
  terlihat di baliknya; glow hijau di bawah kartu dihapus.
```

- [ ] **Step 4: Verifikasi akhir**

Run: `flutter analyze`
Expected: `No issues found!`

Run: `flutter test --reporter expanded 2>&1 | tee "$TEMP/final-tests.txt" | tail -5`
Lalu: `grep -E "\[E\]$" "$TEMP/final-tests.txt" | sed -E 's/^[0-9]+:[0-9]+ [^:]*: //' | sort -u > "$TEMP/final-failures.txt" && comm -13 "$TEMP/baseline-failures.txt" "$TEMP/final-failures.txt"`
Expected: perintah `comm` tidak mencetak apa pun (tidak ada kegagalan baru dibanding baseline). Golden `home_hero_*` dikecualikan kalau Task 4 Step 7 belum dijalankan; sebutkan itu ke user.

- [ ] **Step 5: Commit**

```bash
git add DESIGN.md CHANGELOG.md
git commit -m "docs(design): The Langit Waktu Rule + changelog langit waktu sholat

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

- [ ] **Step 6: Cek manual di HP (laporkan, jangan klaim tanpa dilihat)**

Build debug ke HP, lalu untuk tiap fase (ganti jam HP atau pilih kota dengan zona waktu lain) cek tab Home, Jadwal, Quran, Belajar, Profil, layar Medali, dan layar Kiblat, di preset Emerald gelap dan Night Mosque. Perhatikan: kartu tetap terpisah dari langit, skin kompas Kiblat tidak bertabrakan dengan langit, crossfade halus saat batas fase lewat, dan tidak ada jank saat scroll di Home.
