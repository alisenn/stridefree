# Contributing to StrideFree

Thanks for helping! StrideFree is a free, open-source treadmill app with no ads, no accounts and no server. Every contribution — a device report, a bug, a translation or code — makes it better for everyone.

*Türkçe özet en altta.*

## Ways to help

| What | How |
| --- | --- |
| 🏃 **Device report** — the most valuable one | [Open a device report](https://github.com/alisenn/stridefree/issues/new?template=device_report.yml): brand/model, protocol shown in the app, what works and what doesn't |
| 🐞 **Bug report** | [Open a bug report](https://github.com/alisenn/stridefree/issues/new?template=bug_report.yml) with steps to reproduce |
| 💡 **Feature idea** | [Open a feature request](https://github.com/alisenn/stridefree/issues/new?template=feature_request.yml) |
| 🌍 **Translation** | See [Adding a language](#adding-a-language) |
| 🛠 **Code** | Fork → branch → pull request (see below) |

## Development setup

You need [Flutter](https://docs.flutter.dev/get-started/install) 3.x.

```bash
git clone https://github.com/alisenn/stridefree.git
cd stridefree
flutter pub get
flutter run -d chrome     # quickest: web build, tap "Demo" for a simulated treadmill
flutter run               # phone / simulator (real Bluetooth)
```

No treadmill? **Demo mode** simulates one, so you can work on almost everything without hardware.

## Before you open a pull request

```bash
dart format lib test
flutter gen-l10n          # rebuild AppLocalizations from lib/l10n/*.arb
flutter analyze           # must say "No issues found!"
flutter test              # must pass
```

- Keep pull requests focused — one fix or feature per PR.
- Write code comments, test names and commit messages in English.
- Add or update a test when you change logic (parsers, stats, calories, steps…).
- **User-visible text lives in `lib/l10n/app_<lang>.arb`**, not in the Dart code.
  Add the English string first, then the Spanish and Turkish ones, and use it as
  `Text(l10n.start)`. See [Translations](#translations). Don't worry if your
  Turkish isn't perfect — leave a note in the PR.
- Don't add analytics, ads, trackers, accounts or network calls. Workout data stays on the device — that's a core promise of the app.
- Bluetooth changes: please say which treadmill you tested on.

## Project layout

| Path | What's inside |
| --- | --- |
| `lib/devices.dart` | FTMS parser & driver, heart-rate strap, demo treadmill |
| `lib/fitshow.dart` | FitShow protocol driver |
| `lib/state.dart` | Settings, programs, history, workout engine |
| `lib/l10n/*.arb` | Translations (English template, Spanish, Turkish) |
| `lib/l10n.dart` | Locale accessor (`l10n`) and generated `AppLocalizations` |
| `lib/screens/` | UI |
| `test/` | Unit tests |
| `store/` | Store listings, screenshots, release tooling |

## Translations

All UI text lives in `lib/l10n/app_<lang>.arb`: `app_en.arb` is the template, and
`app_es.arb` and `app_tr.arb` are the translations. They are standard
[Flutter ARB](https://docs.flutter.dev/ui/accessibility-and-internationalization/internationalization)
files and can be edited directly or through Weblate.

`flutter gen-l10n` turns them into `AppLocalizations`
(`lib/l10n/app_localizations*.dart`, ignored by git). `flutter pub get`,
`flutter run`, `flutter test` and `flutter build` do this automatically because
`pubspec.yaml` enables `generate: true`; run `flutter gen-l10n` yourself after
editing an ARB if your editor shows stale strings. Do not commit the generated
files.

Rules of thumb:

- Add the key to `app_en.arb` first, then translate it in the other files. Use a
  descriptive `camelCase` key and keep the `@key` metadata next to it.
- Keep whole sentences in the ARB file. Never concatenate translated fragments in
  Dart — word order changes between languages.
- Use ICU placeholders: `"greeting": "Hello {name}"`, and
  `"{count, plural, one{{count} day} other{{count} days}}"` for plurals. If a
  chunk is a number used by a plural, declare its type in `@key`:
  `"placeholders": {"count": {"type": "int"}}`.
- In code use `l10n.key` (exported by `lib/l10n.dart`). It works in widgets and
  also in models, stats and background notifications, which have no `BuildContext`.
- Language resolution lives in `lib/l10n.dart` (`applyLocale`); the picker is in
  `lib/screens/settings.dart`.

### Weblate

The files are ready to be hosted on [Weblate](https://weblate.org/):

- File format: **ARB**
- File mask: `lib/l10n/app_*.arb`
- Monolingual base language file: `lib/l10n/app_en.arb`
- The `@key` descriptions are shown to translators; screenshots and glossary
  entries can be added from the Weblate UI.

Weblate can push translations as a pull request. After merging, run
`flutter gen-l10n` locally to see them; the generated files are not committed.

### Adding a language

1. Copy `lib/l10n/app_en.arb` to `lib/l10n/app_<code>.arb`, translate the values
   (keep the keys and `@key` metadata) and set `"@@locale": "<code>"`.
2. Run `flutter gen-l10n` (or `flutter pub get`); the new locale is picked up
   automatically and becomes available in `AppLocalizations.supportedLocales`.
3. Add it to the picker: add a `ButtonSegment` for the language in
   `lib/screens/settings.dart` (the current `SegmentedButton`), labelled with its
   native name.
4. Add the code to `ios/Runner/Info.plist` → `CFBundleLocalizations`.

## Releases (maintainers)

1. Bump `version:` in `pubspec.yaml` (both the name and the build number).
2. Write release notes in `store/release-notes/<version>/tr-TR.txt` and `en-US.txt` (max 500 chars).
3. Android: `python store/tools/play_upload.py --build` to validate, then `--commit` to send for review.
4. iOS (macOS + Xcode): `python3 store/tools/appstore_upload.py --build` builds, uploads (also lands in TestFlight), creates the App Store version, fills "What's New" and attaches the build; add `--commit` to send it to App Review. Apple reviews one version at a time, so wait until the previous one is live. Credentials stay outside the repo (`~/stridefree-keys/appstore.json` + the `.p8` key in `~/.appstoreconnect/private_keys/`).

## License

By contributing you agree that your contributions are licensed under the [MIT License](LICENSE).

---

## Türkçe özet

En değerli katkı **cihaz raporu**: bandınızın marka/modelini ve neyin çalışıp neyin çalışmadığını [bu formla](https://github.com/alisenn/stridefree/issues/new?template=device_report.yml) bildirin. Kod katkısı için: fork → dal → PR; göndermeden önce `dart format lib test`, `flutter gen-l10n`, `flutter analyze` ve `flutter test` geçmeli. Ekranda görünen her metin `lib/l10n/app_<dil>.arb` dosyalarında tutulur (`app_en.arb` şablon); kodda `l10n.anahtar` olarak kullanılır. Uygulamaya analitik, reklam, hesap ya da sunucu bağlantısı eklenmez — veriler telefonda kalır.
