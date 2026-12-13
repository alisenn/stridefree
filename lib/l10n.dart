// Simple bilingual (Turkish / English) text infrastructure.
//
// Each text is written in both languages side by side where it is used:
//   Text(tx('Başla', 'Start'))
// Needs no BuildContext; also works in model, stats and notification code.
// The app tree is rebuilt when the language changes (see main.dart).
import 'dart:ui' show PlatformDispatcher;

enum AppLang { tr, en }

/// User's choice: null = follow the phone's language.
AppLang? langOverride;

/// Currently active language.
AppLang get appLang {
  if (langOverride != null) return langOverride!;
  final code = PlatformDispatcher.instance.locale.languageCode;
  return code == 'tr' ? AppLang.tr : AppLang.en;
}

bool get isEn => appLang == AppLang.en;

/// Returns the Turkish or English text, whichever matches the current language.
String tx(String tr, String en) => isEn ? en : tr;
