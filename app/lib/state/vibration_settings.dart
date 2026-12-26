import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class VibrationSettings extends ChangeNotifier {
  static final instance = VibrationSettings();
  static const preferenceKey = 'vibrations_enabled';
  static const defaultEnabled = true;
  static const _haptics = MethodChannel('simple_money/haptics');

  bool enabled = defaultEnabled;
  bool saving = false;

  Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // A fresh install is on; never override an existing off choice.
      enabled = prefs.getBool(preferenceKey) ?? defaultEnabled;
    } catch (_) {
      enabled = defaultEnabled;
    }
    notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    if (saving) return;
    saving = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setBool(preferenceKey, value)) {
        throw StateError('Could not save vibration setting.');
      }
      enabled = value;
    } finally {
      saving = false;
      notifyListeners();
    }
  }

  // All explicit app feedback goes through this preference-aware gateway.
  // Android selects hardware-tuned, semantic effects; iOS uses UIKit-backed
  // Flutter feedback. Never fall back after Android returns normally (the
  // system may deliberately suppress an effect).
  static Future<void> _play(
    String effect,
    Future<void> Function() fallback,
  ) async {
    if (!instance.enabled || kIsWeb) return;
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _haptics.invokeMethod<void>(effect);
        return;
      } on MissingPluginException {
        // Older native host, e.g. a hot-reloaded development build.
      } on PlatformException {
        return;
      }
    }
    if (!instance.enabled) return;
    try {
      await fallback();
    } on PlatformException {
      // Feedback must never interrupt a transaction.
    } on MissingPluginException {
      // Non-mobile hosts may not provide a haptic actuator.
    }
  }

  static Future<void> selectionClick() =>
      _play('selection', HapticFeedback.selectionClick);

  /// Quick keypad feedback, distinct from navigating between sections.
  static Future<void> softTick() =>
      _play('softTick', HapticFeedback.selectionClick);

  /// Very light detents for controls with many possible values.
  static Future<void> sliderTick() =>
      _play('sliderTick', HapticFeedback.selectionClick);

  static Future<void> toggle(bool on) =>
      _play(on ? 'toggleOn' : 'toggleOff', HapticFeedback.lightImpact);

  static Future<void> lightImpact() =>
      _play('impact', HapticFeedback.lightImpact);

  static Future<void> pickup() => _play('pickup', HapticFeedback.mediumImpact);

  static Future<void> confirm() =>
      _play('confirm', HapticFeedback.mediumImpact);

  static Future<void> reject() => _play('reject', HapticFeedback.heavyImpact);
}
