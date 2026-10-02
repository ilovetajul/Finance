// lib/presentation/providers/security_provider.dart

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/app_log.dart';
import '../../data/security/lock_timeout.dart';
import '../../data/security/pin_service.dart';

/// Overridable in tests (fake secret store / fast hashing).
final pinServiceProvider = Provider<PinService>((ref) => PinService());

/// Overridable clock for lifecycle tests.
final appLockClockProvider =
    Provider<DateTime Function()>((ref) => DateTime.now);

class LockSettings {
  final bool pinEnabled;
  final LockTimeout timeout;
  const LockSettings({this.pinEnabled = false, this.timeout = LockTimeout.never});
}

/// Source of truth for the lock layer: whether a PIN is on and the timeout.
class LockSettingsNotifier extends StateNotifier<LockSettings> {
  LockSettingsNotifier(this._pins) : super(const LockSettings());
  final PinService _pins;

  Future<void> reload() async {
    try {
      final enabled = await _pins.isEnabled();
      final timeout = await _pins.loadTimeout();
      if (!mounted) return;
      state = LockSettings(pinEnabled: enabled, timeout: timeout);
    } catch (e, st) {
      appLog('LockSettingsNotifier.reload', e, st);
    }
  }

  Future<void> setTimeout(LockTimeout t) async {
    await _pins.saveTimeout(t);
    if (!mounted) return;
    state = LockSettings(pinEnabled: state.pinEnabled, timeout: t);
  }
}

final lockSettingsProvider =
    StateNotifierProvider<LockSettingsNotifier, LockSettings>(
        (ref) => LockSettingsNotifier(ref.watch(pinServiceProvider)));
