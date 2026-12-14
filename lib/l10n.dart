// Localization layer.
//
// Strings live in lib/l10n/app_<language>.arb; `flutter gen-l10n` generates
// AppLocalizations from them (see l10n.yaml).
//
// Widgets and non-widget code (models, stats, notifications) use the same
// `l10n` accessor; when the language changes, main.dart and SettingsStore
// update it with `applyLocale`.
import 'dart:ui' show Locale, PlatformDispatcher;

import 'l10n/app_localizations.dart';

export 'l10n/app_localizations.dart';

AppLocalizations _current = lookupAppLocalizations(const Locale('en'));

/// Localized strings for the current language.
AppLocalizations get l10n => _current;

/// Applies the app language; falls back to English for unsupported locales.
void applyLocale(Locale locale) {
  _current = lookupAppLocalizations(_supportedLocale(locale));
}

/// The supported locale matching the phone's language.
Locale resolvedSystemLocale() =>
    _supportedLocale(PlatformDispatcher.instance.locale);

Locale _supportedLocale(Locale locale) {
  for (final supported in AppLocalizations.supportedLocales) {
    if (supported.languageCode == locale.languageCode) return supported;
  }
  return const Locale('en');
}
