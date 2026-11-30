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
