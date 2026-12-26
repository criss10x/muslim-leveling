# Home "Sekarang Dulu" Implementation Plan

> Dikerjakan inline (superpowers:executing-plans). Spec: `docs/superpowers/specs/2026-12-26-home-sekarang-dulu-design.md`.

**Goal:** Sholat yang sedang berjalan terlihat dan bisa dicatat dari layar pertama Home, di atas langit waktu sholat.

**Architecture:** Fungsi murni `homeFocusAt` menentukan keadaan panggung dari jadwal, jam, dan catatan hari ini. `HomeStage` hanya menggambar keadaan itu dan meneruskan ketukan ke `HomeTab`, yang tetap memegang seluruh alur pencatatan.

**Tech Stack:** Flutter 3.44.4, ARB (id, en, tr, ms). Test hanya di GitHub Actions; mesin pengembang tanpa Flutter SDK.

## Global Constraints

- Tidak ada perubahan aturan XP, streak, jendela waktu, atau isi peti.
- Warna dari `AppColors`, teks dari `AppText`; tidak ada hex di layar.
- Emas = hadiah, sian = waktu, emerald = aksi. Emas tidak menjadi warna tombol.
- Area sentuh titik sholat minimal 48 x 48 dp.
- Semua teks baru ada di keempat ARB.

### Task 1: Keadaan panggung

**Files:** Create `lib/services/home_focus.dart`, `test/home_focus_test.dart`. Modify `lib/services/game_service.dart`, `test/phase1_locale_gaps_test.dart`.

**Produces:** `HomeFocus homeFocusAt(Timings t, String hhmm, {required Set<String> logged, bool haid, bool chestAvailable})`; `enum PrayerDot { done, now, missed, locked }`; `enum StageAction { none, logPrayer, openChest }`; `GameService.wajibXp`, `GameService.adzanFor`, `isPrayerWindowOpen(..., {String? at})`.

- [ ] Test keadaan: tiap baris tabel spec, batas adzan, terbit, 23:59, 00:00, 02:59, 03:00, beberapa terlewat.
- [ ] XP dasar wajib jadi satu peta, dipakai `logPrayer`, `unlogPrayer`, dan label tombol.
- [ ] Hapus `currentPrayerInfo` dan `isCurrentOrUpcoming` yang tidak lagi dipakai.

### Task 2: Widget panggung dan teks

**Files:** Create `lib/widgets/home_stage.dart`, `test/home_stage_test.dart`. Modify empat ARB, file l10n hasil generate, `lib/theme/app_theme.dart` (`bodySm`, `labelCapsSm` 11 sp), `lib/theme/app_icons.dart` (`plus`).

**Consumes:** Task 1. **Produces:** `HomeStage({required GameState state, required String nickname, required ValueChanged<String> onPrayerTap, required VoidCallback onOpenChest})`; key `home-stage`, `home-stage-action`, `home-dot-<sholat>`.

- [ ] Test: tombol catat, titik terkunci, mode haid tanpa tombol, waktu bergerak, 320/360/412 dp dengan skala 1,0 dan 2,0 di empat bahasa.

### Task 3: Susunan Home

**Files:** Modify `lib/screens/home_tab.dart`.

- [ ] Urutan: panggung, level, peti, akses cepat, quest, sunnah, side quest.
- [ ] Hapus strip HUD, ring, daftar wajib, dan jangkar yang tidak dipakai.
- [ ] Konfirmasi sebelum menghapus catatan sholat; `ErrorRetry` menggantikan teks `DEBUG:`.

### Task 4: Perbaikan tab lain

**Files:** `lib/screens/jadwal_tab.dart` dan pemakai `fontSize` 8 sampai 11 di `lib/screens`, `lib/widgets`.

- [ ] Hitung mundur Jadwal sian; jam memakai JetBrains Mono.
- [ ] `labelCaps` kecil menjadi `labelCapsSm`; `bodyMd` kecil menjadi `bodySm`. Kecuali kartu bagikan (`* q`) dan teks di dalam medali.

### Task 5: Test lama, kontras, golden

- [ ] Sesuaikan test Home yang mengunci susunan lama; tambah tinta panggung ke `sky_contrast_test`.
- [ ] Golden panggung dan layar 360 x 800 dengan font asli; regenerasi lewat workflow `update_goldens`; periksa tiap gambar sebelum commit.
- [ ] CI hijau: analyze, test, APK, AAB.
