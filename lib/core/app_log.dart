// lib/core/app_log.dart
import 'package:flutter/foundation.dart';

/// Development-only logging. Never pass PINs, amounts, notes, names or backup
/// contents here – only operation names and exception types.
void appLog(String where, Object error, [StackTrace? st]) {
  if (kDebugMode) {
    debugPrint('[FinanceFlow] $where: ${error.runtimeType}');
  }
}
