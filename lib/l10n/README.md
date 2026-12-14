# StrideFree translations

UI text lives in these ARB files (standard Flutter/ICU format):

| File | Language |
| --- | --- |
| `app_en.arb` | English — **template**, the source of truth for keys |
| `app_es.arb` | Spanish |
| `app_tr.arb` | Turkish |

`flutter gen-l10n` generates `app_localizations*.dart` from them. The generated
files are ignored by git; `flutter pub get`, `flutter run`, `flutter test` and
`flutter build` do it automatically. After editing an ARB, run
`flutter gen-l10n` (or `flutter pub get`) once to refresh the classes locally. In code the strings are used as `l10n.key` (see `lib/l10n.dart`).

## Weblate

Create a component with:

- File format: **ARB**
- File mask: `lib/l10n/app_*.arb`
- Monolingual base language file: `lib/l10n/app_en.arb`

The `@key` descriptions appear as translator context. To add a new language,
copy `app_en.arb` to `app_<code>.arb`, translate it, run `flutter gen-l10n`, and
add the language to the picker (`lib/screens/settings.dart`). See
[CONTRIBUTING.md](../../CONTRIBUTING.md#translations) for the full guide.

---

**Español:** los textos de la app están en `app_en.arb` (plantilla),
`app_es.arb` y `app_tr.arb`. Se pueden traducir directamente o desde Weblate
(formato ARB, máscara `lib/l10n/app_*.arb`, base `app_en.arb`). Tras cambiar un
ARB, ejecuta `flutter gen-l10n` (o `flutter pub get`); los archivos generados no
se versionan.
