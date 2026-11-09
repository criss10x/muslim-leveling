# Langit Waktu Sholat Design

## Goal

Background di belakang semua tab berganti mengikuti waktu sholat yang sedang berjalan, supaya app terasa lebih hidup dan langsung memberi tahu "sekarang waktu apa" tanpa membaca angka. Langit adalah informasi waktu (keluarga Sian Waktu), bukan hiasan dan bukan hadiah.

## Keputusan

- Bahan: gradient langit digambar kode. Tanpa aset foto.
- Fase: 6, bukan 5. Jam terbit sampai Dzuhur bukan waktu sholat wajib, jadi diisi fase Dhuha.
- Cakupan: kuat di bagian atas layar lalu memudar ke kanvas di belakang kartu. Berlaku untuk semua tab.
- Transisi: fase tetap, crossfade saat masuk fase baru.
- Tema: hanya dua preset gelap (`darkEmerald`, `darkNightMosque`). Tema terang tidak berubah.
- Home: kartu hero dibuat semi-transparan supaya langit terlihat menembus.

## Fase

`enum SkyPhase { subuh, dhuha, dzuhur, ashar, maghrib, isya }` di file baru `lib/services/sky_phase.dart`, dengan fungsi murni:

```dart
SkyPhase skyPhaseAt(Timings t, String hhmm)
```

| Fase | Mulai (inklusif) | Selesai (eksklusif) |
|---|---|---|
| subuh | `t.subuh` | `t.terbit` |
| dhuha | `t.terbit` | `t.dzuhur` |
| dzuhur | `t.dzuhur` | `t.ashar` |
| ashar | `t.ashar` | `t.maghrib` |
| maghrib | `t.maghrib` | `t.isya` |
| isya | `t.isya` | `t.subuh` (lewat tengah malam) |

- Perbandingan jam memakai `GameService.isBefore` yang sudah publik. Tidak ada helper waktu baru.
- Jam sekarang dari `GameService.nowHHmm()`, yang sudah punya `setTestNow` untuk tes.
- Jadwal dari `GameService.current.timings`. Kalau jadwal belum pernah di-fetch, `Timings()` sudah punya nilai default, jadi fase selalu terdefinisi.
- Fase Dhuha mulai di `terbit`, bukan `dhuha`. Langit pagi sudah terang sejak matahari terbit; jendela quest Dhuha tidak ikut berubah.

## Warna

Satu `SkyPalette` per fase, ditaruh sebagai token di `lib/theme/app_theme.dart` (aturan DESIGN.md: tidak ada hex di layar):

- `top`, `mid`, `horizon`: tiga stop gradient vertikal.
- `glowCenter` (`Alignment`) dan `glow` (`Color`): cahaya matahari. Timur rendah untuk Dhuha, atas untuk Dzuhur, barat rendah untuk Ashar. `null` untuk fase tanpa cahaya.
- `stars` (`bool`): hanya Isya.

Nilai awal, diambil dari mockup brainstorming. Nilai akhir ditentukan tes kontras di bawah, bukan selera:

| Fase | top | mid | horizon | glow |
|---|---|---|---|---|
| subuh | `#080C26` | `#13214A` | `#1C4659` | — |
| dhuha | `#0B2742` | `#0F3956` | `#06141F` | `#4A3826` di `Alignment(-0.76, -0.32)` |
| dzuhur | `#0E3550` | `#0A2438` | `#04101A` | `#21607C` di `Alignment(0, -1.2)` |
| ashar | `#1B222D` | `#2A2519` | `#110E08` | `#4D3417` di `Alignment(0.76, -0.36)` |
| maghrib | `#170F30` | `#3A1730` | `#672A22` | — |
| isya | `#060A1A` | `#03060F` | `#03060F` | — |

- Gradient memudar ke `AppColors.background`, bukan ke `#000000`. Preset Night Mosque (`#071923`) ikut benar tanpa palet terpisah.
- Geometri: langit menempati 0–50% tinggi layar. Stop `horizon` di sekitar 33%, lalu memudar penuh ke kanvas sebelum 50%. Setengah bawah layar tetap kanvas Night Watch.

## Lapisan background

Ubah `AmbientBackground` di `lib/widgets/common.dart`. Tidak ada widget pembungkus baru.

- Tema gelap: lapisan `RadialGradient` yang sekarang diganti `_SkyLayer(phase)`. Urutan stack: langit, kunang-kunang, konten.
- `_SkyLayer` dibungkus `RepaintBoundary`. Kunang-kunang repaint tiap frame, langit tidak boleh ikut.
- Pergantian fase: `AnimatedSwitcher` dengan `FadeTransition`, 1200 ms, `Curves.easeOut`, key = fase. Kalau `MediaQuery.disableAnimationsOf(context)` true, durasinya nol.
- Bintang Isya: `CustomPainter` statis, sekitar 12 titik di posisi tetap (seed tetap), di area langit saja, `shouldRepaint` false. Tanpa animasi.
- Kunang-kunang tetap seperti sekarang di semua fase.
- Tema terang: cabang `isLightTheme` tidak diubah sama sekali.

Kapan fase dihitung ulang:

1. `initState`.
2. `Timer.periodic` tiap 1 menit.
3. Lifecycle `resumed` (tambah `WidgetsBindingObserver` di state yang sama).
4. `GameService.stateVersion` berubah. Ini sudah tercakup saat lokasi ganti, karena fetch jadwal berakhir di `GameService.setTimings` lalu `_save`, yang menaikkan `stateVersion`.

`setState` hanya dipanggil kalau fase hasil hitung berbeda dari fase sekarang. Timer dan listener dilepas di `dispose`.

`AmbientBackground` juga dipakai `SplashScreen`, `AchievementsScreen`, dan `QiblaScreen`. Ketiganya ikut mendapat langit tanpa kode tambahan. `QiblaScreen` punya skin kompas sendiri, jadi wajib dicek visual di tiap fase.

## Kartu hero Home

Ubah `_heroRank` di `lib/screens/home_tab.dart`, khusus tema gelap:

- Warna dasar dan ujung gradient `AppColors.surfaceContainerLow` diganti `AppColors.surfaceContainerLow.withValues(alpha: heroSkyAlpha)`. Nilai awal `heroSkyAlpha = 0.72`, disimpan sebagai konstanta di `app_theme.dart`. Nilai final = nilai terkecil yang lolos tes kontras.
- Wash tier, pola Islami, dan border tetap.
- `boxShadow` emerald di hero dihapus untuk tema gelap. Alasannya: dengan kartu tembus, bayangan di bawah kartu ikut terlihat sebagai kabut hijau di dalam kartu. Pemisahan kartu dari langit sekarang dibawa oleh border dan langit itu sendiri, sesuai The Never Double Count Rule.
- Tanpa `BackdropFilter`.
- Tema terang tidak berubah.

## Aturan baru di DESIGN.md

Tambahkan di bagian Colors → Named Rules:

**The Langit Waktu Rule.** Langit di latar adalah informasi waktu, bukan hiasan dan bukan hadiah. Langit hanya mengisi setengah atas layar; setengah bawah tetap kanvas. Ashar memakai oker redup dan tidak boleh menyerupai Emas Pahala. Maghrib memakai bara gelap dan tidak boleh menyerupai warna error. Hanya tema gelap yang punya langit.

Perbarui juga paragraf Overview "Lapangan hitam murni" dan bagian Layout tentang `AmbientBackground` supaya menyebut langit waktu.

## Testing

Tes baru:

- `test/sky_phase_test.dart`: `skyPhaseAt` di setiap batas fase (menit tepat batas masuk fase baru, satu menit sebelumnya masih fase lama), 00:30 → isya, 03:00 → isya, dan jadwal default `Timings()`.
- `test/sky_contrast_test.dart`: untuk tiap fase dan tiap stop langit (`top`, `mid`, `horizon`, `glow`), campurkan dasar hero dengan `Color.alphaBlend(surfaceContainerLow.withValues(alpha: heroSkyAlpha), stop)`, lalu cek kontras terhadap warna teks yang benar-benar dipakai hero: ≥ 4,5:1 untuk `AppColors.onSurface`, `AppColors.onSurfaceVariant`, dan `AppColors.primary` (label, sapaan, readout XP); untuk `inkPrimary` dan `inkSecondary` semua tier (judul rank, `headlineMd`, teks besar) syaratnya "hampir tidak lebih buruk dari hari ini": kontras di atas langit ≥ min(3,0; kontras kartu solid) − 0,3. Toleransi 0,3 diputuskan user 2026-11-09 bersama `heroSkyAlpha = 0.80` dan glow Dzuhur `#1C5269`, karena tinta tier gelap (Mythic Honor, Grandmaster, Epic) mepet 3:1 sehingga langit apa pun yang lebih terang dari kartu pasti menurunkannya sedikit. Beberapa tinta tier tema gelap sudah gagal sebelum fitur ini (mis. Mythic Immortal `#111827`, 1,01:1); perbaikannya terpisah dari fitur ini. Dijalankan untuk kedua preset gelap. Helper kontras ditulis di file tes (rumus WCAG yang sama dengan `_contrast` di `home_tab.dart`).
- `test/ambient_background_test.dart`: dengan `GameService.setTestNow`, fase yang dirender sesuai jam; mengganti jam lalu memicu `stateVersion` mengganti fase; tema terang tidak merender `_SkyLayer`.

Tes yang perlu disesuaikan:

- `test/home_hero_hybrid_test.dart`: asersi warna hero tema gelap (alpha baru, tanpa `boxShadow`).
- `test/home_hero_preview_test.dart`: golden tema gelap berubah. Regenerate di Ubuntu saja.
- Golden yang merender `AmbientBackground` wajib mengunci jam lewat `GameService.setTestNow`, supaya PNG-nya tidak bergantung pada jam CI. Per 2026-11-09 tidak ada golden seperti itu; tes non-golden yang merender `DashboardShell` tidak mengasersi warna langit, jadi tidak perlu dikunci.

Gate sebelum commit: `flutter analyze` bersih dan seluruh `flutter test` hijau.

Cek manual di HP: tiap fase lewat `setTestNow` versi debug atau dengan mengganti jam HP, tab Home, Jadwal, Quran, Belajar, Profil, plus Kiblat, di kedua preset gelap.

## Di luar cakupan

- Tema terang (Emerald siang, Mushaf).
- Posisi matahari atau bulan yang bergerak mengikuti jam.
- Foto atau ilustrasi per waktu.
- Fase tahajud (sepertiga malam terakhir).
- Pengaturan untuk mematikan langit di Profil.
- Langit berbeda per tab.
