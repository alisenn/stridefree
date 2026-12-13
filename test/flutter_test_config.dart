import 'dart:async';

import 'package:stride_free/l10n.dart';

/// Tests run in Turkish by default (regardless of the test machine's language).
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  langOverride = AppLang.tr;
  await testMain();
}
