import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ar.dart';

/// The app language ('en' or 'ar'), saved on the phone.
class AppLanguage {
  static const String _key = 'language';

  static final ValueNotifier<String> code = ValueNotifier<String>('en');

  static bool get isArabic => code.value == 'ar';

  static Locale get locale => Locale(code.value);

  /// Reads the saved choice. Call once before runApp.
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_key);
      if (saved == 'ar' || saved == 'en') code.value = saved!;
    } catch (_) {
      // Keep English if the setting can't be read.
    }
  }

  static Future<void> set(String value) async {
    code.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, value);
    } catch (_) {}
  }
}

/// [en] in the app language. The English text is the key; a text with no
/// Arabic entry stays English. `{name}` placeholders are filled from [args]:
/// `tr('{n} km', {'n': 3.2})`.
String tr(String en, [Map<String, Object?> args = const {}]) {
  var text = AppLanguage.isArabic ? (arabic[en] ?? en) : en;
  args.forEach((key, value) => text = text.replaceAll('{$key}', '$value'));
  return text;
}
