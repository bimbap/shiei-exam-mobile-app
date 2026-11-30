import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../auth/token_storage.dart';

/// Singleton controller managing the app's interface language (ID / EN).
/// Defaults to Bahasa Indonesia ('id') for the school edition.
class LocaleController extends ChangeNotifier {
  LocaleController._();

  static final LocaleController instance = LocaleController._();

  String _languageCode = 'id';

  String get languageCode => _languageCode;
  bool get isEn => _languageCode == 'en';
  bool get isId => _languageCode == 'id';
  String get intlLocale => isEn ? 'en_US' : 'id_ID';
  Locale get locale => isEn ? const Locale('en', 'US') : const Locale('id', 'ID');

  Future<void> init() async {
    final saved = await TokenStorage.getLocale();
    if (saved == 'en' || saved == 'id') {
      _languageCode = saved!;
    } else {
      _languageCode = 'id';
    }
    Intl.defaultLocale = intlLocale;
    notifyListeners();
  }

  Future<void> setLanguage(String code) async {
    final normalized = code == 'en' ? 'en' : 'id';
    if (_languageCode == normalized) return;
    _languageCode = normalized;
    Intl.defaultLocale = intlLocale;
    notifyListeners();
    await TokenStorage.saveLocale(normalized);
  }

  Future<void> toggleLanguage() async {
    await setLanguage(isEn ? 'id' : 'en');
  }
}

/// Concise bilingual string selector matching the active [LocaleController].
String tr(String id, String en) => LocaleController.instance.isEn ? en : id;

/// Localizes default subject labels (e.g. "Umum" ↔ "General") stored in the database.
String localizeSubject(String? raw) {
  final cleaned = raw?.trim() ?? '';
  if (cleaned.isEmpty || cleaned.toLowerCase() == 'umum' || cleaned.toLowerCase() == 'general') {
    return tr('Umum', 'General');
  }
  return cleaned;
}

/// Bidirectionally localizes historical violation detail strings stored in the database
/// so both legacy Indonesian logs and newer English logs match the active interface language.
String localizeViolationDetail(String? raw) {
  final text = raw?.trim() ?? '';
  if (text.isEmpty) return '';

  const pairs = <List<String>>[
    [
      'Tirai notifikasi, jendela mengambang, atau aplikasi overlay terdeteksi di atas layar ujian.',
      'Notification shade, floating window, or overlay app detected over the exam screen.',
    ],
    [
      'Tangkapan layar berhasil diambil saat ujian berlangsung.',
      'A screenshot was captured during the exam.',
    ],
    [
      'Percobaan tangkapan layar (kombinasi tombol hardware screenshot) terdeteksi.',
      'Screenshot attempt (hardware screenshot button combination) detected.',
    ],
    [
      'Siswa tidak kembali ke aplikasi ujian setelah panggilan telepon berakhir.',
      'Student did not return to the exam app after the phone call ended.',
    ],
    [
      'Siswa keluar dari aplikasi ujian di luar jendela kontrol panggilan.',
      'Student left the exam app outside the call control window.',
    ],
    [
      'Aplikasi diminimalkan atau siswa mencoba keluar ke menu utama.',
      'App was minimized or student attempted to exit to the home screen.',
    ],
    [
      'Mode layar terbagi (Split Screen / Multi-Window) terdeteksi aktif saat ujian berlangsung.',
      'Split-screen / multi-window mode was detected active during the exam.',
    ],
    [
      'Jendela mengambang atau overlay terdeteksi aktif.',
      'Floating window or overlay detected active.',
    ],
    [
      'Bluetooth terdeteksi aktif saat sesi ujian berlangsung.',
      'Bluetooth was detected active during the exam session.',
    ],
    [
      'Layar eksternal, kabel HDMI, atau screen mirror nirkabel terdeteksi tersambung.',
      'External display, HDMI cable, or wireless screen mirroring detected.',
    ],
    [
      'Dikeluarkan paksa oleh pengawas ujian.',
      'Removed from the exam session by the proctor.',
    ],
  ];

  final isEn = LocaleController.instance.isEn;
  final lower = text.toLowerCase();

  for (final pair in pairs) {
    if (lower == pair[0].toLowerCase() || lower == pair[1].toLowerCase()) {
      return isEn ? pair[1] : pair[0];
    }
  }

  // Prefix-based matches with dynamic reason suffix
  const idFloatingPrefix = 'aplikasi mengambang terdeteksi aktif:';
  const enFloatingPrefix = 'floating app detected active:';
  if (lower.startsWith(idFloatingPrefix)) {
    final suffix = text.substring(idFloatingPrefix.length).trim();
    return isEn ? 'Floating app detected active: $suffix' : text;
  }
  if (lower.startsWith(enFloatingPrefix)) {
    final suffix = text.substring(enFloatingPrefix.length).trim();
    return isEn ? text : 'Aplikasi mengambang terdeteksi aktif: $suffix';
  }

  return text;
}
