import 'app_updater_service.dart';

/// Decides when the "update available" notice is due.
///
/// Every time the app comes to the front with a newer version out, even after
/// the notice was closed: closing it means "not now", not "never".
class UpdateReminder {
  final Future<UpdateInfo?> Function() check;
  final DateTime Function() now;

  UpdateReminder({required this.check, this.now = DateTime.now});

  /// How long an answer is good for. GitHub limits how often it can be asked,
  /// and flipping between two apps should not ask it each time.
  static const _freshFor = Duration(minutes: 10);

  UpdateInfo? _pending;
  DateTime? _checkedAt;

  /// The update to announce now, if any.
  Future<UpdateInfo?> next() async {
    final last = _checkedAt;
    if (last != null && now().difference(last) < _freshFor) return _pending;
    try {
      _pending = await check();
      _checkedAt = now();
    } catch (_) {
      // Offline, most likely. Not remembered as an answer, so the next time
      // the app is opened it asks again.
    }
    return _pending;
  }
}
