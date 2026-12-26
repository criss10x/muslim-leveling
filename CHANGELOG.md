# Changelog

All notable user-facing changes. Newest first.

## [Unreleased]

### Added
- Latar di belakang semua tab (tema gelap) kini mengikuti waktu sholat: indigo
  saat Subuh, biru pagi saat Dhuha (terbit sampai Dzuhur), langit tinggi saat
  Dzuhur, oker redup saat Ashar, bara di ufuk saat Maghrib, dan malam
  berbintang dari Isya sampai Subuh. Berganti pelan saat masuk waktu baru, dan
  langsung kalau "kurangi animasi" aktif di HP.
- Beranda (tema gelap) punya siluet masjid di kaki langit, dengan jendela
  menyala saat Subuh, Maghrib, dan Isya, serta bulan sabit saat Maghrib dan
  Isya. Langit di semua tab lebih berlapis dan berbintang di malam hari.
- Home dibuka dengan sholat yang sedang berjalan: nama sholat, hitung mundur
  yang bergerak tiap menit, satu tombol "Catat", dan lima titik sholat hari ini.
  Kalau sholat sekarang sudah dicatat, tombolnya menawarkan sholat terlewat yang
  masih bisa dicatat. Semuanya terlihat tanpa menggulir.
- Menghapus catatan sholat wajib di Home sekarang minta konfirmasi dulu.

### Changed
- Kartu hero di Home (tema gelap) sedikit tembus supaya langit waktu sholat
  terlihat di baliknya; glow hijau di bawah kartu dihapus.
- Kartu level di Home lebih ringkas, peti harian jadi satu baris, dan Akses Cepat
  menjadi kisi 4 x 2. Strip angka, ring, dan daftar sholat wajib yang lama
  digabung ke panggung sholat.
- Hitung mundur di Jadwal berwarna sian (waktu), bukan emas (hadiah).
- Teks kecil di seluruh app minimal 11sp; sebelumnya ada yang 8sp.
- Semua layar yang dibuka dari Home, Quran, Belajar, dan Profil memakai header
  yang sama: tombol kembali, judul, dan aksi di posisi yang tetap.
- Emas hanya untuk hadiah: pilihan di Dzikir dan pemutar Quran kini emerald,
  dan label Makkiyah/Madaniyah kini netral.
- Modul Belajar yang terkunci lebih mudah dibaca di semua tema.

### Fixed
- Label XP Dzuhur di hari Jumat menulis +25, padahal yang diberikan +20.
- Tab Al-Quran: kolom cari tidak lagi memotong langit dengan pita hitam.
- Tema terang: teks Arab di Hadis dan Renungan, serta beberapa judul, tidak lagi
  putih di atas putih. Latar layar Renungan tidak lagi hitam.
- Keterangan progres di bawah Renungan tidak terpotong lagi di layar sempit.
- Daftar Hadis sekarang punya judul dan tombol kembali.
- Kartu "Sholat berikutnya" di Jadwal tidak terpotong lagi di layar sempit.
- Hari Penting saat offline memakai tahun Hijriah yang benar, bukan selalu 1447.
- Profil: ikon Google di tombol masuk, jalur bar XP terlihat, dan garis Statistik
  tidak dobel.
- Kegagalan memuat Home menampilkan pesan dan tombol "Coba lagi", bukan teks
  `DEBUG`.

## [1.1.4] - 2026-09-27

### Added
- Home menyambut dengan nama Anda: kartu hero kini dibuka sapaan
  "Assalamualaikum, {nama}" (Turki: "Selamün Aleyküm"), menggantikan label
  "CURRENT RANK" yang generik. Kalau nama belum diisi, yang tampil adalah nama
  default yang sama dengan di onboarding — bukan lagi nama aplikasi.
- "Hari Penting" (tanggal-tanggal hijriah) pindah dari tombol tersembunyi di tab
  Jadwal menjadi tile Akses Cepat ke-6 di Home, jadi jatuh tempo puasa/Idul
  Fitri terlihat tanpa membuka tab lain.
- Turkish (Türkçe) and Malay (Bahasa Melayu) — the app now ships 4 languages
  (id, en, tr, ms). Both are picked the same way as English: Profile > App
  language, or onboarding page 1. Language names are shown in their own
  language, so someone whose phone is in the wrong language can still find
  theirs.
- Automatic ARB translation (`arb_ai.yaml`, run with `arb_ai`). Adding a
  language is now: add the code to `targets`, run the tool, run
  `flutter gen-l10n`. Only new/changed keys are sent to the API — re-running
  after a one-line copy change costs a few seconds, not a full re-translation.
  The parity test guards every language, not just en.
- Quotes from the scholars (32) and Hijri month / important-date names are now
  translated too, so "Kata Ulama" and the Hijri dates stop being Indonesian in
  the other languages. Scholar names stay as-is (they are proper names).

### Changed
- Baris logo + nama aplikasi + ikon gear di atas kartu hero dihapus. Identitas
  aplikasi sudah dibawa medallion tier dan label di nav bawah, jadi baris itu
  mengulang tiga kali di satu layar. Setelan tetap satu ketukan lagi: tab
  "Profil" di nav bawah.
- Baris "nama • Lv N" di kartu hero dihapus; angka level pindah sebaris dengan
  bar progres XP supaya tidak ada dua penunjuk level di satu kartu.

### Fixed
- Nama pengguna yang belum diisi tidak lagi ditampilkan sebagai nama aplikasi
  ("Muslim Leveling • Lv 1") di kartu hero — jatuh ke nama default yang sama
  dengan onboarding. Tab Profil juga tidak lagi memakai nama default berbeda
  ("Muslim Warrior") dari yang dipakai layar lain.
- Malay and Indonesian share ~80% of their vocabulary, so the old
  "is this Indonesian prose?" guard flagged correct Malay as untranslated
  (149 false positives). Replaced with a measured ratio check that catches the
  real failure — a locale that is still a copy of the template.

## [1.1.3] - 2026-09-19

### Fixed
- Onboarding asks for the battery exemption again (the "no restrictions"
  dialog). It was dropped in 01a15fc along with the exact-alarm prompt, but
  the two are not equivalent: exact-alarm falls back to `inexactAllowWhileIdle`
  while the battery exemption has no fallback, so Xiaomi/Oppo/Vivo killed the
  adhan alarm whenever the app was closed.

### Added
- Onboarding page 3 spells out what the Arabic terms mean ("Ikhwan is Arabic
  for male, akhwat for female") instead of asking the question bare — the old
  copy was only answerable by people who already knew the words, and the
  English build was worse off than the Indonesian one. The gender sheet in
  Profile carries the same gloss.
- Onboarding resumes where you left off (page + gender + city) instead of
  starting over when Android kills the app mid-flow.

### Removed
- Achievement share button (unlock popup + medal detail dialog) and the
  `share_card.dart` achievement card behind it. Sharing an achievement pushed
  the user's streak/level in other people's faces — medals are a private
  milestone now. Verse sharing (`quran_share_sheet.dart`) is unchanged.

### Fixed
- Quran share sheet and Daily Highlight were hardcoded Indonesian: English
  users saw "Bagikan Ayat", "Gradasi", "Terjemahan". All strings now come
  from ARB.
- Onboarding page 5 could dead-end when the city list failed to load; offline
  was reported as "city not found" instead of a retry.

## [1.9.1] - 2026-07-23

### Fixed
- Adzan reminders no longer fire ~7 hours late (timezone pinned to Asia/Jakarta).
- Prayer schedule Aladhan fallback works again when Kemenag is down (cityName passed).
- Idle animation tickers no longer burn CPU in light mode / non-effect tiers.
- Home load I/O parallelized; avatar photos downsampled to screen size.
- JSON parse failures in game/achievement state reported to Sentry.

### Security / ops
- Local signing secrets stay gitignored (`key.properties`, `*.jks`).
- Removed tracked Supabase key screenshot from the tree.

## [1.9.0] - 2026-07-22

### Added
- Strava-like light theme + Electric Jade brand pair.
- Pure black dark canvas.

### Fixed
- Google login release SHA-1 path + OAuth callback.
- Cloud backup merge on signed-in only.
