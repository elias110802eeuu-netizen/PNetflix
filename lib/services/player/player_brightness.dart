import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Brightness in the player, from 0 to [max].
///
/// Up to 1 it is the phone's own screen brightness. Past that the screen can
/// give no more, so the picture itself is lifted: whites clip and colors go
/// strong or pale, which is the price of seeing a dark scene in daylight.
/// Where the app cannot reach the screen, on a computer, the picture is dimmed
/// instead, so the whole range works everywhere.
class PlayerBrightness {
  static const double max = 2;

  /// Never quite black, or there would be no seeing the way back.
  static const double min = 0.05;

  static const _channel = MethodChannel('com.pnetflix.app/brightness');

  final ValueNotifier<double> level = ValueNotifier(1);

  /// The screen's brightness on the way in, to leave it as it was. Null where
  /// the app does not control the screen.
  double? _screenBefore;
  bool _isChanged = false;
  bool _isDisposed = false;

  Future<void> start() async {
    try {
      final now = await _channel.invokeMethod<double>('get');
      if (_isDisposed || now == null || now < 0) return;
      _screenBefore = now;
      if (!_isChanged) level.value = now.clamp(min, 1);
    } on MissingPluginException {
      // A computer. The picture does all the work.
    } on PlatformException catch (e) {
      debugPrint('[PlayerBrightness] screen not read: $e');
    }
  }

  void set(double value) {
    _isChanged = true;
    level.value = value.clamp(min, max);
    if (_screenBefore != null) _setScreen(level.value.clamp(min, 1));
  }

  /// Gives the screen back as it was found. Also for when the app is left: the
  /// iPhone would keep the player's brightness everywhere else.
  void release() {
    final before = _screenBefore;
    if (!_isChanged || before == null) return;
    // Android sets the window's brightness, not the phone's. A negative value
    // lets go of it, which also gives automatic brightness back.
    _setScreen(defaultTargetPlatform == TargetPlatform.android ? -1 : before);
  }

  /// Takes it again after [release].
  void resume() {
    if (_isChanged) set(level.value);
  }

  void dispose() {
    release();
    _isDisposed = true;
    level.dispose();
  }

  Future<void> _setScreen(double value) async {
    try {
      await _channel.invokeMethod<void>('set', value);
    } catch (e) {
      debugPrint('[PlayerBrightness] screen not set: $e');
    }
  }

  /// What the picture has to do for [level], or null to be left alone.
  ColorFilter? filterFor(double level) {
    if (level > 1) {
      final extra = level - 1;
      // Mostly gain, which keeps blacks black, and a little lift, since gain
      // alone does nothing for what is nearly black.
      return _filter(gain: 1 + extra * 0.9, lift: extra * 28);
    }
    return _screenBefore == null && level < 1 ? _filter(gain: level) : null;
  }

  static ColorFilter _filter({required double gain, double lift = 0}) =>
      ColorFilter.matrix([
        gain, 0, 0, 0, lift, //
        0, gain, 0, 0, lift,
        0, 0, gain, 0, lift,
        0, 0, 0, 1, 0,
      ]);
}
