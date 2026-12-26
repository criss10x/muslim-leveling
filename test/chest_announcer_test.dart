import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Penjaga popup selebrasi chest harian.
///
/// Dua kegagalan senyap yang harus dicegah:
/// 1. Invokasi lama `_showChestReveal` kembali (dialog datar tanpa confetti)
///    — penggantinya belum dibuat, dan user kembali ke popup yang jelek.
/// 2. Copywriting tidak mengandung "Alhamdulillah" — popup 5 wajib tanpa
///    hamd justru menurunkan maknanya dibanding popup side quest biasa yang
///    sudah memakainya.
void main() {
  final announcer = File('lib/widgets/chest_announcer.dart');
  final homeTab = File('lib/screens/home_tab.dart');
  final arbs = ['id', 'en', 'ms', 'tr']
      .map((l) => File('lib/l10n/app_$l.arb'))
      .map((f) => f.readAsStringSync())
      .toList();

  test('announcer chest memakai pola side quest announcer', () {
    final src = announcer.readAsStringSync();
    expect(src, contains('showGeneralDialog'), reason: 'bagian dari alur overlay');
    expect(src, contains('GlassPanel'), reason: 'panel kaca ala side quest');
    expect(src, contains('ConfettiBurst'), reason: 'selebrasi memakai confetti');
    expect(src, contains('disableAnimations'),
        reason: 'reduced motion harus dihormati (confetti & spring)');
    expect(src, contains('Semantics'),
        reason: 'aksesibilitas: popup punya label semantik');
    // Pemicu claim jangan buat dialog lama lagi — harus jalan lewat announcer.
    expect(homeTab.readAsStringSync(), isNot(contains('_showChestReveal')),
        reason: 'dialog lama harus dihapus, bukan hanya tidak dipanggil');
    // showChestAnnouncer harus dipanggil di baris kode, bukan di komentar.
    // KN2 menyembunyikan pemanggilan dengan komentar — aturan ini menangkapnya.
    final home = homeTab.readAsStringSync();
    final invocations =
        home.split('\n').where((l) => l.contains('showChestAnnouncer('));
    expect(invocations, isNotEmpty,
        reason: '_claimChest harus memanggil showChestAnnouncer (bukan dialog)');
    for (final line in invocations) {
      final trimmed = line.trim();
      expect(
        trimmed.startsWith('//') || trimmed.startsWith('*'),
        isFalse,
        reason: 'baris "$trimmed" hanya komentar, bukan pemanggilan; '
            'dialog lama kembali aktif',
      );
    }
  });

  test('mini chest tanpa confetti (jujur: 3/4 wajib bukan 5/5)', () {
    final src = announcer.readAsStringSync();
    // Confetti dibungkus kondisi full, bukan ditampilkan selereng.
    final confetti = RegExp(
      r'if \(!MediaQuery.*disableAnimations.*&&\s*full\)',
      multiLine: true,
    ).hasMatch(src);
    expect(confetti, isTrue,
        reason: 'confetti hanya muncul saat chest full (5/5 wajib)');
  });

  test('Alhamdulillah ada di copywriting 4 locale', () {
    for (var i = 0; i < arbs.length; i++) {
      final arb = arbs[i];
      expect(arb, contains('chestTitleFull'),
          reason: 'locale $i: kunci chestTitleFull hilang');
      // Bentuk belia per locale: Indonesia "Alhamdulillah", Turki "Elhamdülillah".
      final lokal = [
        'Alhamdulillah, Lengkap!',
        'Alhamdulillah, Complete!',
        'Alhamdulillah, Lengkap!',
        'Elhamdülillah, Tamam!',
      ][i];
      final key = RegExp('"chestTitleFull":\\s*"([^"]+)"').firstMatch(arb)!.group(1)!;
      expect(key, lokal,
          reason: 'locale $i: chestTitleFull tidak terisi dengan lokalmu');
    }
  });

  test('ChestRevealState membawa jumlah wajib (done) untuk judul mini', () {
    final src = File('lib/services/game_service.dart').readAsStringSync();
    expect(src, contains('final int done;'),
        reason: 'field done pada ChestRevealState diperlukan untuk mini');
    // Setiap call site `return ChestRevealState(` di claimDailyChest harus
    // mengisi done: todayWajibCount. (Deklarasi constructor tidak ikut karena
    // tidak diawali `return`.)
    final callSites = RegExp(
      r'return ChestRevealState\((?:[^;]*?);',
      multiLine: true,
      dotAll: true,
    ).allMatches(src);
    expect(callSites, isNotEmpty);
    for (final m in callSites) {
      expect(m.group(0), contains('done: todayWajibCount'),
          reason: 'return ChestRevealState untuk chest tanpa field done: '
              'yang kosong = penuh default 5, tidak aman jika mini chest');
    }
  });
}
