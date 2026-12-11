import 'package:screen_brightness/screen_brightness.dart';

/// Keeps the screen at maximum brightness while a barcode is shown, so
/// cashier scanners read it reliably. [raise] remembers the level it replaced
/// and [restore] puts it back; raising twice keeps the original level.
class BrightnessGuard {
  double? _before;
  bool _raised = false;

  Future<void> raise() async {
    try {
      _before ??= await ScreenBrightness.instance.application;
      await ScreenBrightness.instance.setApplicationScreenBrightness(1.0);
      _raised = true;
    } catch (_) {
      // Brightness control unavailable; barcode contrast still helps.
    }
  }

  Future<void> restore() async {
    if (!_raised) return;
    _raised = false;
    try {
      final before = _before;
      if (before != null) {
        await ScreenBrightness.instance.setApplicationScreenBrightness(before);
      } else {
        await ScreenBrightness.instance.resetApplicationScreenBrightness();
      }
    } catch (_) {}
  }
}
