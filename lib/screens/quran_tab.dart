import 'dart:async';

import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../services/quran_data.dart';
import '../services/quran_progress.dart';
import '../services/quran_api.dart';
import '../services/quran_bookmark.dart';
import 'quran_reader.dart';
import 'quran_bookmarks_screen.dart';
import '../widgets/rub_el_hizb_badge.dart';
import '../l10n/app_localizations.dart';
import '../l10n/quran_texts.g.dart';

class QuranTab extends StatefulWidget {
  const QuranTab({super.key});

  @override
  State<QuranTab> createState() => _QuranTabState();
}

class _QuranTabState extends State<QuranTab> {
  List<QuranSurah> _all = const [];
  String _query = '';
  bool _loading = true;
  bool _failed = false;
  List<QuranSearchHit> _verseHits = const [];
  // Acuan "surat + nomor ayat" yang diketik user (mis. "Al-Baqarah 286").
  ({QuranSurah surah, int ayah})? _ayahRef;
  bool _searchingVerses = false;
  bool _truncated = false; // hasil dipotong di 30, masih ada match lain
  Timer? _debounce;
  // Urutan request pencarian: hasil lama dibuang kalau query sudah berubah
  // (stale-response race).
  int _searchSeq = 0;
  // Controller eksplisit: SliverPersistentHeader membangun ulang child-nya
  // saat scroll, dan TextField tanpa controller berisiko kehilangan isinya.
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
    quranProgress.addListener(_onProgressChanged);
    quranProgress.load();
    quranBookmarks.load();
  }

  @override
  void dispose() {
    quranProgress.removeListener(_onProgressChanged);
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  /// Debounce 400ms lalu cari di terjemahan (lazy index, satu kali).
  void _onQueryChanged(String v) {
    _debounce?.cancel();
    _searchSeq++; // setiap ketikan invalidasi hasil yang sedang berjalan
    setState(() {
      _query = v;
      _verseHits = const [];
      _ayahRef = null;
      _searchingVerses = false;
      _truncated = false;
    });
    final q = v.trim();
    if (q.length < 3) return; // kata pendek → terlalu banyak hasil
    // Acuan ayat diperiksa SEBELUM kata: "Al-Baqarah 286" juga cocok dengan
    // nama surat, jadi tanpa jalur ini hasilnya cuma daftar surat.
    final ref = QuranData.parseAyahRef(_all, q);
    if (ref != null) {
      setState(() => _ayahRef = ref);
      return;
    }
    // Mulai spinner SEKARANG (bukan setelah debounce): kalau surat tidak
    // cocok, tanpa ini user lihat flash "Tidak ditemukan" selama 400ms.
    if (quranData.search(_all, q).isEmpty) {
      setState(() => _searchingVerses = true);
    }
    _debounce = Timer(const Duration(milliseconds: 400), () async {
      final seq = _searchSeq;
      // Nama surat sudah cocok → hasil ayat tidak relevan; jangan scan.
      if (quranData.search(_all, q).isNotEmpty) return;
      if (!mounted) return;
      try {
        final res = await quranData.searchVerses(
          q,
          english: quranUseEnglish(Localizations.localeOf(context)),
        );
        // Hasil lama (query sudah berubah) → buang.
        if (!mounted || seq != _searchSeq) return;
        setState(() {
          _verseHits = res.hits;
          _truncated = res.truncated;
        });
      } finally {
        // Spinner mati walau searchVerses melempar (defensif).
        if (mounted && seq == _searchSeq) {
          setState(() => _searchingVerses = false);
        }
      }
    });
  }

  void _onProgressChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    try {
      final list = await quranData.surahs();
      if (!mounted) return;
      setState(() {
        _all = list;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  /// Isi kotak cari dengan [v] lalu jalankan pencariannya. Dipakai tombol
  /// bantuan di dalam kotak cari dan tombol di jendela bantuan.
  void _applyExample(String v) {
    _searchController.text = v;
    _searchController.selection = TextSelection.collapsed(offset: v.length);
    _onQueryChanged(v);
  }

  /// Jendela "Cara mencari".
  ///
  /// Dulu panduannya kartu setinggi ~198dp yang duduk di aliran daftar. Di HP
  /// itu terasa terlalu tinggi (keluhan user: "terlalu tinggi") dan ia menekan
  /// daftar surat ke bawah. Sekarang hanya tombol ikon di kotak cari; tiga cara
  /// mencari baru dijelaskan setelah user MEMINTA, lewat jendela ini.
  Future<void> _showSearchHelp() async {
    final onExample = _applyExample;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => _SearchHelpSheet(
        onExample: (v) {
          Navigator.of(ctx).pop();
          onExample(v);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_failed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Text(
            AppL10n.of(context).qtLoadFailed,
            style: AppText.bodyLg().copyWith(color: AppColors.onSurfaceVariant),
          ),
        ),
      );
    }

    final ref = _ayahRef;
    // Saat acuan ayat aktif, daftar surat disembunyikan supaya kartu ayatnya
    // yang jadi jawaban tunggal — bukan tenggelam di bawah 114 baris surat.
    final list = ref != null
        ? const <QuranSurah>[]
        : quranData.search(_all, _query);
    // Aksen disembunyikan saat teks sistem membesar: di 1,5× judul butuh 180px
    // sementara slotnya hanya 133,8px (320dp) — dekorasi tidak lagi kebagian
    // ruang. Judul membawa informasi, kaligrafi tidak.
    final showKhat = MediaQuery.textScalerOf(context).scale(24) <= 30;

    return SafeArea(
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        // FittedBox(scaleDown) sudah jadi pola di app ini untuk
                        // label yang harus utuh (HeroButton, common.dart). Ia
                        // melayout anaknya tanpa batas lalu menskalakan saat
                        // paint, jadi judul tak pernah ter-ellipsis — hanya
                        // mengecil seperlunya. Terukur 2026-09-21 dgn font
                        // bundel asli: di 320dp @2,0x judul butuh 232,8px
                        // sedangkan tanpa kaligrafi pun hanya tersedia 228px —
                        // satu baris mustahil, dan yang salah bukan ukurannya
                        // melainkan keputusan mengorbankan informasi demi aksen.
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            AppL10n.of(context).tabQuran,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.headlineMd().copyWith(
                              color: AppColors.onSurface,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      if (showKhat)
                        // Kaligrafi sebagai aksen, bukan informasi — karena itu
                        // diredupkan dan tidak diberi semantik. FittedBox menjaga
                        // agar aksen tak pernah overflow.
                        //
                        // Lebarnya DIBATASI 96px, BUKAN Expanded: Expanded
                        // memberinya setengah ruang Row (130px di 360dp) padahal
                        // tintanya hanya ~86px — ruang mati yang direbut dari
                        // judul, yang lalu terpotong "Al-Qur…" karena hanya dapat
                        // 110px di 320dp. Terukur 2026-09-21 dgn font bundel asli:
                        // judul butuh 116,4px (id) / 121,2px (tr, ms). Judul
                        // membawa informasi, aksen tidak — judul yang menyusut.
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 96),
                          child: ExcludeSemantics(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                'القرآن',
                                textDirection: TextDirection.rtl,
                                maxLines: 1,
                                style: AppText.headlineMd().copyWith(
                                  color: AppColors.goldInk.withValues(
                                    alpha: 0.75,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      const SizedBox(width: AppSpacing.sm),
                      IconButton(
                        tooltip: AppL10n.of(context).qtBookmarkTooltip,
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const QuranBookmarksScreen(),
                          ),
                        ),
                        icon: Icon(
                          Icons.bookmark_border,
                          color: AppColors.primary,
                          size: 22,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    AppL10n.of(context).qtSubtitle,
                    style: AppText.bodyMd().copyWith(
                      color: AppColors.onSurfaceVariant,
                    ),
                  ),
                  if (_lastSurah case final surah?) ...[
                    const SizedBox(height: AppSpacing.md),
                    _ResumeReadingCard(
                      surah: surah,
                      ayah: quranProgress.ayah!,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => QuranReader(
                            surah: surah,
                            initialAyah: quranProgress.ayah,
                          ),
                        ),
                      ),
                    ),
                  ],
                  // Posisi lama (ke-2 dst): baris ramping gaya list item, bukan
                  // kartu. Hanya muncul saat ada ≥2 riwayat — nol biaya tempat
                  // untuk user yang baru punya satu posisi baca.
                  for (final entry in quranProgress.previousEntries)
                    if (_surahOf(entry.surah) case final surah?)
                      _RecentReadingRow(
                        surah: surah,
                        ayah: entry.ayah,
                        isFirst: entry == quranProgress.previousEntries.first,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => QuranReader(
                              surah: surah,
                              initialAyah: entry.ayah,
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
          SliverPersistentHeader(
            pinned: true,
            delegate: _SearchHeader(
              extent: _SearchHeader.extentFor(context),
              child: TextField(
                controller: _searchController,
                onChanged: _onQueryChanged,
                style: AppText.bodyMd().copyWith(color: AppColors.onSurface),
                decoration: InputDecoration(
                  // Hint pendek supaya tak pernah terpotong.
                  hintText: AppL10n.of(context).qtSearchHint,
                  hintStyle: AppText.bodyMd().copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                  // Tanpa helperText: contoh pencarian sudah ada di tombol
                  // bantuan di dalam field ini, dan dulu barisnya cuma
                  // mengulang hal yang sama sambil memakan tinggi header.
                  prefixIcon: Icon(
                    Icons.search,
                    color: AppColors.onSurfaceVariant,
                  ),
                  // Tombol bantuan: menggantikan kartu panduan setinggi ~198dp
                  // yang dulu menekan daftar surat. Ikonnya kecil (18dp) supaya
                  // terbaca sebagai tombol di dalam field, tapi kotak tapnya
                  // tetap 48dp (ambang sentuh Android).
                  suffixIcon: Semantics(
                    button: true,
                    label: AppL10n.of(context).qtSearchHelpTitle,
                    child: Tooltip(
                      message: AppL10n.of(context).qtSearchHelpTitle,
                      child: InkWell(
                        onTap: _showSearchHelp,
                        customBorder: const CircleBorder(),
                        // Tidak const: warna diambil dari AppColors yang
                        // mengikuti tema aktif.
                        child: SizedBox(
                          width: 48,
                          height: 48,
                          child: Center(
                            child: Icon(
                              Icons.help_outline,
                              size: 18,
                              color: AppColors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  filled: true,
                  fillColor: AppColors.surfaceContainerLow,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          ),
          if (ref != null)
            SliverPadding(
              padding: const EdgeInsets.only(
                left: AppSpacing.md,
                right: AppSpacing.md,
                top: AppSpacing.xs,
                bottom: AppSpacing.xxl * 2,
              ),
              sliver: SliverToBoxAdapter(child: _AyahRefCard(ref: ref)),
            )
          else if (list.isEmpty && _query.trim().length >= 3)
            _searchingVerses
                ? const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: CircularProgressIndicator()),
                  )
                : _verseHits.isEmpty
                ? SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Text(
                        AppL10n.of(
                          context,
                        ).qtSearchEmpty(QuranData.exampleAyahRef),
                        style: AppText.bodyMd().copyWith(
                          color: AppColors.onSurfaceVariant,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : SliverPadding(
                    padding: const EdgeInsets.only(
                      left: AppSpacing.md,
                      right: AppSpacing.md,
                      top: AppSpacing.xs,
                      bottom: AppSpacing.xxl * 2,
                    ),
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.only(left: 4, bottom: 8),
                            child: Text(
                              _truncated
                                  ? AppL10n.of(
                                      context,
                                    ).qtVerseHitsTruncated(_verseHits.length)
                                  : AppL10n.of(
                                      context,
                                    ).qtVerseHits(_verseHits.length),
                              style: AppText.labelCaps().copyWith(
                                color: AppColors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                        SliverList.builder(
                          itemCount: _verseHits.length,
                          itemBuilder: (_, i) => _VerseHitRow(
                            hit: _verseHits[i],
                            query: _query.trim(),
                            surah: _surahOf(_verseHits[i].surahNumber),
                          ),
                        ),
                      ],
                    ),
                  )
          else if (list.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Text(
                  AppL10n.of(context).qtSurahNotFound,
                  style: AppText.bodyMd().copyWith(
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.only(
                left: AppSpacing.md,
                right: AppSpacing.md,
                top: AppSpacing.xs,
                bottom: AppSpacing.xxl * 2,
              ),
              sliver: SliverList.builder(
                itemCount: list.length,
                itemBuilder: (_, i) => _SurahRow(surah: list[i]),
              ),
            ),
        ],
      ),
    );
  }

  /// Surat dari posisi baca terakhir, kalau masih ada di daftar.
  QuranSurah? get _lastSurah {
    final n = quranProgress.surahNumber;
    if (n == null || !quranProgress.hasProgress) return null;
    for (final s in _all) {
      if (s.number == n) return s;
    }
    return null;
  }

  QuranSurah? _surahOf(int n) {
    for (final s in _all) {
      if (s.number == n) return s;
    }
    return null;
  }
}

/// Kartu aksi "kembali ke bacaan terakhir". Menempel di atas daftar surat
/// selama ada posisi yang tersimpan.
class _ResumeReadingCard extends StatelessWidget {
  final QuranSurah surah;
  final int ayah;
  final VoidCallback onTap;

  const _ResumeReadingCard({
    required this.surah,
    required this.ayah,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: AppL10n.of(context).qtContinueReadingDetail(surah.nameLatin, ayah),
      child: Material(
        color: AppColors.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppRadius.xxl),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.xxl),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.play_arrow, color: AppColors.onPrimary),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        AppL10n.of(context).qtContinueReading,
                        style: AppText.bodyLg().copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        AppL10n.of(context).qtSurahAyah(surah.nameLatin, ayah),
                        style: AppText.bodyMd().copyWith(
                          color: AppColors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Baris ramping "bacaan sebelumnya": satu posisi lama di bawah kartu utama.
/// Gaya list item (seperti _SurahRow), bukan kartu, supaya tetap jelas
/// sekunder di bawah kartu "Lanjutkan membaca" tanpa menambah bobot visual.
class _RecentReadingRow extends StatelessWidget {
  final QuranSurah surah;
  final int ayah;
  final bool isFirst;
  final VoidCallback onTap;

  const _RecentReadingRow({
    required this.surah,
    required this.ayah,
    required this.isFirst,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    return Padding(
      padding: EdgeInsets.only(top: isFirst ? AppSpacing.xs : 0),
      child: Semantics(
        button: true,
        label: l10n.qtContinueReadingDetail(surah.nameLatin, ayah),
        child: Material(
          color: Colors.transparent,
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
                  Icon(
                    Icons.history,
                    size: 18,
                    color: AppColors.onSurfaceVariant,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      // Label "Bacaan sebelumnya" hanya di baris pertama; baris
                      // kedua cukup nama + ayat supaya tidak mengulang label.
                      isFirst
                          ? '${l10n.qtRecentReading} · '
                                '${l10n.qtSurahAyah(surah.nameLatin, ayah)}'
                          : l10n.qtSurahAyah(surah.nameLatin, ayah),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyMd().copyWith(
                        color: AppColors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: AppColors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SurahRow extends StatelessWidget {
  final QuranSurah surah;
  const _SurahRow({required this.surah});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Semantics(
        button: true,
        label: AppL10n.of(context).qtOpenSurah(surah.nameLatin),
        child: Material(
          color: AppColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(AppRadius.xxl),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.xxl),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => QuranReader(surah: surah)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  // Proporsional, bukan angka mati: patokan 108px menyisakan
                  // terlalu sedikit untuk kolom arti di layar 360dp sehingga
                  // artinya membungkus dan tinggi baris berayun antar surat.
                  final arabicWidth = (constraints.maxWidth * 0.3).clamp(
                    0.0,
                    108.0,
                  );

                  return Row(
                    children: [
                      RubElHizbBadge(number: surah.number),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              surah.nameLatin,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.titleLg().copyWith(
                                color: AppColors.onSurface,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              surahMeaning(AppL10n.of(context), surah.number),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.bodyMd().copyWith(
                                fontSize: 12,
                                color: AppColors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _RevelationChip(
                                    label: surahRevelation(
                                      AppL10n.of(context),
                                      surah.revelation,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.sm),
                                  Icon(
                                    Icons.auto_stories,
                                    size: 14,
                                    color: AppColors.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: 2),
                                  Text(
                                    '${surah.ayahCount}',
                                    style: AppText.bodyMd().copyWith(
                                      fontSize: 12,
                                      color: AppColors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      // Diciutkan bila perlu, bukan dipotong: nama Arab
                      // terpanjang (mis. المنافقون) dulu kena ellipsis karena
                      // berebut ruang dengan chevron.
                      SizedBox(
                        width: arabicWidth,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text(
                              surah.nameArabic,
                              textDirection: TextDirection.rtl,
                              maxLines: 1,
                              style: AppText.titleLg().copyWith(
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Chip tempat turun surat. Dibedakan lewat bentuk (isian vs garis tepi),
/// bukan warna: emas milik hadiah dan sian milik waktu.
class _RevelationChip extends StatelessWidget {
  final String label;
  const _RevelationChip({required this.label});

  @override
  Widget build(BuildContext context) {
    final isMakkiyah = label.toLowerCase() == 'makkiyah';

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: isMakkiyah ? AppColors.surfaceContainerHigh : null,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(
          color: isMakkiyah
              ? AppColors.surfaceContainerHigh
              : AppColors.outlineVariant,
        ),
      ),
      child: Text(
        label,
        style: AppText.labelCapsSm().copyWith(
          color: AppColors.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Search field yang menempel di atas saat daftar di-scroll. Tingginya dihitung
/// dari skala teks aktif, bukan angka mati: contentPadding TextField tidak ikut
/// membesar saat pengguna menaikkan ukuran teks sistem, tapi tinggi barisnya
/// iya — extent tetap akan menjepit field. Garis bawah hanya muncul ketika ada
/// konten yang lewat di belakangnya, supaya header tidak terlihat mengambang
/// saat daftar masih di puncak.
/// Isi jendela "Cara mencari": tiga jalan masuk yang benar-benar dikenali
/// parser. Tiap contoh WAJIB menghasilkan sesuatu; contoh yang tidak
/// menghasilkan apa-apa lebih buruk daripada tidak ada panduan sama sekali.
/// Kebenarannya dijaga test `quran_search_help_test.dart`, bukan komentar ini.
class _SearchHelpSheet extends StatelessWidget {
  final ValueChanged<String> onExample;

  const _SearchHelpSheet({required this.onExample});

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    // SafeArea WAJIB: dengan tombol navigasi Android (bukan gesture), baris
    // terakhir jendela tertutup nav bar — keluhan user. Semua bottom sheet lain
    // di app ini juga membungkus dirinya dengan SafeArea.
    return SafeArea(
      top: false,
      child: Container(
        // padding & jarak sengaja rapat: terukur 324dp di 320x568 (57% tinggi
        // layar) saat masih longgar, dan itu menekan daftar surat ke bawah.
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm + 2,
          AppSpacing.md,
          AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: AppColors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: Column(
          // MainAxisSize.min WAJIB: dengan isScrollControlled true, jendela
          // memberi tinggi maksimum, dan Column default (max) ikut melar sampai
          // hampir satu layar penuh. Terukur 494dp dari 568dp sebelum ini.
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.lightbulb_outline,
                  size: 16,
                  color: AppColors.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  l10n.qtSearchHelpTitle,
                  style: AppText.bodyMd().copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                    color: AppColors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _HelpRow(
              example: QuranData.exampleAyahRef,
              label: l10n.qtSearchHelpRef,
              icon: Icons.my_location,
              onTap: onExample,
            ),
            _HelpRow(
              // Bentuk nomor, untuk yang lebih hafal nomor surat daripada
              // namanya. Parser menerima titik juga ("2.286").
              example: '2:286',
              label: l10n.qtSearchHelpNumber,
              icon: Icons.tag,
              onTap: onExample,
            ),
            _HelpRow(
              // Kata yang lazim dicari; "kesabaran" ada di 92 ayat terjemahan.
              example: 'kesabaran',
              label: l10n.qtSearchHelpMeaning,
              icon: Icons.translate,
              onTap: onExample,
            ),
            _HelpRow(
              // Arti surat juga cocok: "sapi" menemukan Al-Baqarah.
              example: 'sapi',
              label: l10n.qtSearchHelpSurah,
              icon: Icons.menu_book_outlined,
              onTap: onExample,
            ),
          ],
        ),
      ),
    );
  }
}

/// Satu baris panduan: chip contoh (bisa ditap) + keterangan singkat.
class _HelpRow extends StatelessWidget {
  final String example;
  final String label;
  final IconData icon;
  final ValueChanged<String> onTap;

  const _HelpRow({
    required this.example,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: () => onTap(example),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              Icon(icon, size: 15, color: AppColors.primary),
              const SizedBox(width: AppSpacing.sm),
              // Chip contoh: dibatasi ruangnya supaya contoh panjang (Turki)
              // tidak mendorong keterangan keluar layar 320dp.
              Flexible(
                flex: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Text(
                    example,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodyMd().copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                flex: 6,
                child: Text(
                  label,
                  style: AppText.bodyMd().copyWith(
                    fontSize: 12,
                    color: AppColors.onSurfaceVariant,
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

class _SearchHeader extends SliverPersistentHeaderDelegate {
  final Widget child;
  final double extent;

  const _SearchHeader({required this.child, required this.extent});

  /// Tinggi yang dibutuhkan header pada skala teks aktif: padding vertikal
  /// Container + contentPadding bawaan OutlineInputBorder (20 atas, 20 bawah)
  /// + tinggi satu baris bodyMd yang ikut diskalakan.
  ///
  /// Helper "mis. Al-Baqarah 286" sudah DIBUANG dari field (contohnya ada di
  /// tombol bantuan, jadi barisnya cuma mengulang), sehingga tingginya kembali
  /// ke satu baris. Kalau helper ditambahkan lagi, tambahkan barisnya di sini
  /// atau field-nya terjepit.
  static double extentFor(BuildContext context) {
    const containerPadding = AppSpacing.sm * 2;
    const contentPadding = 40.0;
    // Diturunkan dari bodyMd, bukan angka salinan: kalau gaya teksnya berubah,
    // extent ikut menyesuaikan dan field tidak diam-diam terjepit lagi.
    final base = AppText.bodyMd();
    final lineHeight =
        MediaQuery.textScalerOf(context).scale(base.fontSize!) * base.height!;
    return containerPadding + contentPadding + lineHeight;
  }

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    // overlapsContent hanya true kalau sliver lain menimpa header ini, bukan
    // saat header menimpa konten — untuk pinned header, shrinkOffset > 0 adalah
    // sinyal "sudah menempel di atas daftar" yang benar.
    final menempel = overlapsContent || shrinkOffset > 0;
    // SizedBox wajib: SliverPersistentHeader melayout anaknya dengan tinggi
    // maksimum, bukan tight. Kalau anaknya lebih pendek dari extent yang
    // dideklarasikan, paintExtent jadi lebih kecil dari layoutExtent dan
    // Flutter meng-assert. alignment memusatkan field supaya sisa ruangnya
    // terbagi rata, bukan menumpuk di bawah.
    return SizedBox(
      height: extent,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          // Diam di tempat: langit tembus. Menempel: menutup daftar di bawahnya.
          color: AppColors.background.withValues(
            alpha: (shrinkOffset / 16).clamp(0.0, 1.0),
          ),
          border: Border(
            bottom: menempel
                ? BorderSide(color: AppColors.outlineVariant)
                : BorderSide.none,
          ),
        ),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.md,
          AppSpacing.sm,
        ),
        child: child,
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _SearchHeader oldDelegate) =>
      oldDelegate.extent != extent || oldDelegate.child != child;
}

/// Kartu jawaban untuk acuan "surat + nomor ayat" (mis. "Al-Baqarah 286").
/// Tap → QuranReader lompat langsung ke ayat itu. Terjemahannya dimuat dari
/// aset surat yang sama dengan yang dipakai reader — jadi yang ditampilkan di
/// sini pasti ayat yang sama yang dibuka nanti.
class _AyahRefCard extends StatefulWidget {
  final ({QuranSurah surah, int ayah}) ref;
  const _AyahRefCard({required this.ref});

  @override
  State<_AyahRefCard> createState() => _AyahRefCardState();
}

class _AyahRefCardState extends State<_AyahRefCard> {
  String? _text; // null = masih memuat

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _AyahRefCard old) {
    super.didUpdateWidget(old);
    // ref berubah (user mengetik acuan lain) → muat ulang.
    if (old.ref.surah.number != widget.ref.surah.number ||
        old.ref.ayah != widget.ref.ayah) {
      _text = null;
      _load();
    }
  }

  Future<void> _load() async {
    final r = widget.ref;
    try {
      final ayahs = await quranData.ayahs(
        r.surah.number,
        english: quranUseEnglish(Localizations.localeOf(context)),
      );
      final t = r.ayah >= 1 && r.ayah <= ayahs.length
          ? ayahs[r.ayah - 1].translation
          : '';
      if (mounted) setState(() => _text = t);
    } catch (_) {
      // ponytail: aset korup jangan bikin layar kosong — kartunya tetap
      // membuka ayat yang diminta walau preview-nya gagal.
      if (mounted) setState(() => _text = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.ref;
    return Semantics(
      button: true,
      label: AppL10n.of(context).qtOpenSurahAyah(r.surah.nameLatin, r.ayah),
      child: Material(
        color: AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.xxl),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.xxl),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => QuranReader(surah: r.surah, initialAyah: r.ayah),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    RubElHizbBadge(number: r.surah.number),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.surah.nameLatin,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.titleLg().copyWith(
                              color: AppColors.onSurface,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            AppL10n.of(
                              context,
                            ).qtAyahOf(r.ayah, r.surah.ayahCount),
                            style: AppText.labelCaps().copyWith(
                              color: AppColors.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.arrow_forward,
                      size: 18,
                      color: AppColors.onSurfaceVariant,
                    ),
                  ],
                ),
                if (_text case final t?)
                  if (t.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      t,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyMd().copyWith(
                        color: AppColors.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Satu baris hasil pencarian ayat dalam terjemahan. Tap → buka QuranReader
/// langsung ke ayat yang dimaksud.
class _VerseHitRow extends StatelessWidget {
  final QuranSearchHit hit;
  final String query;
  final QuranSurah? surah;

  const _VerseHitRow({
    required this.hit,
    required this.query,
    required this.surah,
  });

  /// Potong [text] jadi ~90 karakter di sekitar match [q], supaya kata yang
  /// dicari selalu terlihat (bukan terpotong ellipsis di akhir kalimat).
  /// Return null kalau q kosong/tidak ketemu → tampilkan teks apa adanya.
  String? _snippet(String text, String q) {
    final idx = text.toLowerCase().indexOf(q);
    if (idx < 0 || text.length <= 90) return null;
    var start = idx - 35;
    var end = idx + q.length + 50;
    if (start < 0) {
      start = 0;
      end = 90;
    }
    if (end > text.length) end = text.length;
    return (start > 0 ? '…' : '') +
        text.substring(start, end) +
        (end < text.length ? '…' : '');
  }

  /// RichText dengan kata kunci di-highlight (bold + warna primer).
  List<TextSpan> _highlight(String text, String q) {
    final spans = <TextSpan>[];
    if (q.isEmpty) {
      spans.add(TextSpan(text: text));
      return spans;
    }
    var rest = text;
    final lowerQ = q.toLowerCase();
    while (true) {
      final idx = rest.toLowerCase().indexOf(lowerQ);
      if (idx < 0) {
        spans.add(TextSpan(text: rest));
        break;
      }
      if (idx > 0) spans.add(TextSpan(text: rest.substring(0, idx)));
      final match = rest.substring(idx, idx + q.length);
      spans.add(
        TextSpan(
          text: match,
          style: TextStyle(
            color: AppColors.primary,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
      rest = rest.substring(idx + q.length);
      if (rest.isEmpty) break;
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final snippet = _snippet(hit.translation, query);
    final shown = snippet ?? hit.translation;
    final baseStyle = AppText.bodyMd().copyWith(
      color: AppColors.onSurface,
      height: 1.4,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Material(
        color: AppColors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          onTap: () {
            if (surah == null) return;
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    QuranReader(surah: surah!, initialAyah: hit.ayahNumber),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text(
                      '${hit.surahNumber}',
                      style: AppText.labelCaps().copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        // Nama surat belum termuat → sebut nomornya saja.
                        surah == null
                            ? AppL10n.of(context).qbSurahName(hit.surahNumber)
                            : AppL10n.of(
                                context,
                              ).qtSurahAyah(surah!.nameLatin, hit.ayahNumber),
                        style: AppText.bodyMd().copyWith(
                          color: AppColors.onSurfaceVariant,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text.rich(
                        TextSpan(children: _highlight(shown, query)),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: baseStyle,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Icon(
                  Icons.chevron_right,
                  color: AppColors.onSurfaceVariant,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
