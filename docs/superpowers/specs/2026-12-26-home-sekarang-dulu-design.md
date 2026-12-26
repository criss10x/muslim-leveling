# Home "Sekarang Dulu" Design

Status: disetujui 2026-12-26. Rencana: `docs/superpowers/plans/2026-12-26-home-sekarang-dulu.md`.

## Goal

Saat app dibuka, pengguna langsung melihat sholat yang sedang berjalan dan bisa mencatatnya tanpa scroll. Langit waktu sholat menjadi panggung bagian ini, bukan sekadar latar di belakang kartu.

Ukuran berhasil: di layar 360 x 800 dp dengan skala font 1,0, nama sholat, hitung mundur, tombol catat, dan kelima titik sholat terlihat penuh tanpa scroll.

## Masalah yang diselesaikan

- Daftar sholat wajib sekarang bagian ke-5 di Home, sekitar 940 dp dari atas (perkiraan dari ukuran di kode).
- Jumlah sholat wajib tampil tiga kali: ring, judul daftar, dan peti harian.
- Sorotan sian di daftar wajib jatuh pada sholat yang belum masuk waktu dan masih terkunci (`isCurrentOrUpcoming` hanya benar untuk jam yang belum lewat). Sholat yang sudah bisa dicatat justru tidak disorot.
- Hitung mundur di Home tidak punya timer, jadi angkanya diam sampai ada perubahan state lain.
- Pada hari Jumat baris Dzuhur menulis +25 XP, padahal `GameService.logPrayer` memberi 20.
- `currentPrayerInfo` memakai nama sholat berbahasa Indonesia di semua bahasa.

## Susunan baru

| Urutan | Bagian | Asal |
|---|---|---|
| 1 | Panggung sholat | baru; menggantikan strip HUD, ring, dan daftar wajib |
| 2 | Kartu level | hero lama, diringkas, tanpa sapaan |
| 3 | Peti harian | tetap, dibuat satu baris ringkas |
| 4 | Akses cepat | 8 pintasan tetap, kisi 4 x 2 tanpa kartu pembungkus |
| 5 | Quest harian | tetap |
| 6 | Bonus quest sunnah | tetap, hitungan `n/8` sudah ada di judulnya |
| 7 | Side quest | tetap, judul mendapat hitungan `n/4` yang dulu ada di ring |

Mockup menampilkan tiga pintasan dan "Lainnya". Spesifikasi ini memakai kedelapan pintasan langsung, supaya tidak ada fitur yang butuh satu ketukan tambahan.

## Panggung sholat

Isi dari atas ke bawah, langsung di atas langit tanpa kartu:

1. Sapaan di kiri, streak emas di kanan.
2. Judul besar (`displayHero(40)`).
3. Baris waktu sian, misalnya "Maghrib · 1j 12m lagi".
4. Aksi utama (`HeroButton` yang sudah ada).
5. Lima titik sholat: Subuh, Dzuhur, Ashar, Maghrib, Isya. Hari Jumat, Dzuhur berlabel Jumat.

### Keadaan

"Terbuka" berarti `isPrayerWindowOpen` benar dan sholat belum dicatat. Aturan jendela tidak berubah: terbuka dari adzan sampai 03:00.

| Keadaan | Judul | Aksi utama |
|---|---|---|
| Waktu sholat berjalan, belum dicatat | nama sholat ini | Catat sholat ini, +XP |
| Waktu sholat berjalan, sudah dicatat | nama sholat ini + tanda tercatat | sholat terlewat terbaru yang masih terbuka; tidak ada tombol kalau kosong |
| Terbit sampai Dzuhur | sholat berikutnya (Dzuhur atau Jumat) | Catat Subuh kalau masih terbuka; selain itu tidak ada tombol |
| 03:00 sampai Subuh | Subuh | tidak ada tombol |
| 5 dari 5 tercatat | "5 dari 5 selesai" | Buka peti harian kalau belum dibuka; selain itu tidak ada tombol |
| Mode haid aktif | nama sholat waktu ini | tidak ada tombol; tampil "mode haid · streak di-freeze" |

Baris tabel dibaca dari bawah: mode haid mengalahkan 5 dari 5, dan 5 dari 5 mengalahkan keadaan waktu.

Mode haid sengaja tanpa ajakan mencatat. Tombol besar "Catat Ashar" tidak pantas ditampilkan kepada pengguna yang sedang haid. Titik sholat tetap bisa ditekan seperti sekarang.

### Titik sholat

| Keadaan | Bentuk | Ketukan |
|---|---|---|
| Tercatat | lingkaran emerald terisi + centang | dialog "Batalkan catatan?" |
| Waktu ini, belum dicatat | cincin sian + titik di tengah | lembar pilihan bonus yang sudah ada |
| Terlewat, masih terbuka | cincin emerald + tanda tambah | lembar pilihan bonus yang sudah ada |
| Belum masuk waktu | cincin samar | toast alasan terkunci yang sudah ada |

- Bentuk selalu berbeda, jadi keadaan tidak bergantung pada warna saja.
- Area sentuh minimal 48 x 48 dp. Tiap titik punya label semantik berisi nama, jam adzan, dan keadaannya.
- Dialog pembatalan baru: sekarang pembatalan langsung terjadi tanpa konfirmasi. Titik kecil lebih mudah tersentuh daripada baris penuh, dan pembatalan mengurangi XP.

### Pembaruan waktu

Panggung memeriksa ulang tiap menit dan saat app kembali aktif, pola yang sama dengan `AmbientBackground`.

## Bagian lain

- **Kartu level**: medali rank, nama rank, level, bar XP, dan sisa XP. Dasar 80% dan kunci kontras `AppSky.heroSkyAlpha` tetap. Efek teks bergradien pada nama rank diganti satu warna tier.
- **Peti harian**: emas untuk hadiah, bukan sian. Tombol "Buka" tetap emerald karena emas tidak boleh menjadi warna tombol.
- **Akses cepat**: ikon tanpa kotak berlapis, label Plus Jakarta Sans 12 sp, maksimal dua baris. Lencana selesai pada Renungan tetap.
- **Gagal memuat**: teks merah `DEBUG: ...` diganti pesan biasa dan tombol "Coba lagi". Detail error tetap di log.

## Perbaikan kecil di tab lain

- Jadwal: hitung mundur memakai sian, bukan emas.
- Jadwal: jam memakai JetBrains Mono dari `AppText`, bukan font `monospace` sistem.
- Token `AppText.bodySm()` 12 sp ditambahkan; `labelCapsSm` naik dari 10 ke 11 sp.
- Penulisan `fontSize` 8 sampai 11 langsung di `lib/screens` dan `lib/widgets` diganti token. Pengecualian: kartu bagikan dan teks di dalam medali, karena ukurannya mengikuti gambar, bukan layar.

## Struktur kode

| File | Tugas |
|---|---|
| `lib/services/home_focus.dart` (baru) | Fungsi murni: jadwal, jam, catatan hari ini, mode haid, dan status peti menjadi satu keadaan panggung. Tanpa widget. |
| `lib/widgets/home_stage.dart` (baru) | Menggambar keadaan itu dan meneruskan ketukan. Tidak menulis data. |
| `lib/screens/home_tab.dart` | Menyusun bagian. Kode strip, ring, dan daftar wajib dihapus. |
| `lib/services/game_service.dart` | XP dasar wajib dipindah ke satu fungsi yang dipakai `logPrayer` dan label tombol. Nilainya tidak berubah. |

Pencatatan tetap lewat `_togglePrayer`: lembar bonus, toast XP, medali, dan layar naik level tidak berubah.

## Kontras

Dihitung dari token di `app_theme.dart` terhadap semua stop langit di dua tema gelap. Titik terburuk selalu cahaya Dzuhur.

| Tinta | Kontras terendah | Pemakaian |
|---|---|---|
| `onSurface` | 6,58 | judul |
| `onSurfaceVariant` | 5,00 | sapaan, label titik |
| `tertiary` (sian) | 5,12 | baris waktu |
| `secondaryFixed` (emas) | 6,60 | streak |
| `primary` (emerald) | 4,44 | ikon saja, bukan teks kecil |
| `outline` | 2,69 | tidak dipakai di panggung; cincin samar memakai `onSurfaceVariant` |

Aturan ini dikunci dengan menambah kasus di `test/sky_contrast_test.dart`. Tema terang tidak punya langit; panggungnya berada di atas kanvas biasa.

## Teks dan bahasa

Teks baru masuk ke keempat ARB (id, en, tr, ms): label catat, tanda tercatat, 5 dari 5, dialog pembatalan, dan label semantik. Hitung mundur, mode haid, "Batal", dan "Coba lagi" memakai kunci yang sudah ada.

## Pengujian

- Unit `home_focus`: tiap baris tabel keadaan, batas tepat di adzan, terbit, 23:59, 00:00, 02:59, dan 03:00, beberapa sholat terlewat sekaligus, serta Jumat.
- Widget panggung: catat, buka dialog batal, titik terkunci, mode haid tanpa tombol, dan hitung mundur berubah setelah satu menit.
- Tata letak: 320, 360, dan 412 dp, skala font 1,0 dan 2,0, empat bahasa, tanpa overflow. Ukuran berhasil di atas diuji pada 360 x 800.
- Tes lama yang mengunci susunan Home lama disesuaikan, bukan dihapus tanpa pengganti. Tes hitungan sunnah tetap menjaga `sunnahKeys` sama dengan daftar baris.
- Gulir dari widget home screen ke daftar quest harus tetap jalan.
- Golden diperbarui sekali di akhir lewat workflow `update_goldens`, lalu setiap gambar diperiksa sebelum di-commit.

Mesin ini tidak punya Flutter SDK, jadi semua test dijalankan di GitHub Actions.

## Di luar cakupan

- Susunan ulang tab Jadwal, Belajar, Quran, dan Profil. Itu tahap berikutnya dengan spesifikasi sendiri.
- Aturan XP, streak, jendela waktu, dan isi peti.
- Nama tab, emoji, dan warna tema.
- Teks peti "Selesaikan 5 wajib", walau peti kecil sebenarnya sudah terbuka di 3 sholat.
