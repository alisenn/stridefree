import 'dart:async';
import 'dart:ui' show Locale;

import 'package:stride_free/l10n.dart';

/// Tests run in Turkish by default (regardless of the test machine's language).
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  applyLocale(const Locale('tr'));
  await testMain();
}
