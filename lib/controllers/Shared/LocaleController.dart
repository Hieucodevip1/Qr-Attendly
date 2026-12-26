import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

/// Controls the app language and remembers the user's choice between launches.
class LocaleController extends GetxController {
  static const String _storageKey = 'app_locale';
  static const Locale englishLocale = Locale('en', 'US');
  static const Locale vietnameseLocale = Locale('vi', 'VN');

  final GetStorage _box = GetStorage();

  /// Vietnamese is the default language; English is only used when the user
  /// explicitly picked it before.
  final Rx<Locale> currentLocale = vietnameseLocale.obs;

  @override
  void onInit() {
    super.onInit();
    final saved = _box.read<String>(_storageKey);
    currentLocale.value = saved == 'en' ? englishLocale : vietnameseLocale;
  }

  bool get isVietnamese => currentLocale.value.languageCode == 'vi';

  String get currentLanguageName =>
      isVietnamese ? 'Tiếng Việt' : 'English';

  void setLocale(Locale locale) {
    if (currentLocale.value == locale) return;
    currentLocale.value = locale;
    _box.write(_storageKey, locale.languageCode);
    Get.updateLocale(locale);
  }

  void toggleLocale() {
    setLocale(isVietnamese ? englishLocale : vietnameseLocale);
  }
}
