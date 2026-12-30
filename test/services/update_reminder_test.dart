import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/updater/app_updater_service.dart';
import 'package:playtorriomov/services/updater/update_reminder.dart';

final _update = UpdateInfo(
  currentVersion: '1.0.0',
  latestVersion: '1.0.1',
  downloadUrl: '',
  releaseNotes: '',
  publishedAt: DateTime(2026),
  isMacOS: false,
);

void main() {
  test('announces it on every opening, asking GitHub once', () async {
    var asked = 0;
    final reminder = UpdateReminder(
      check: () async {
        asked++;
        return _update;
      },
    );
    expect(await reminder.next(), _update);
    expect(await reminder.next(), _update);
    expect(asked, 1);
  });

  test('finds a version published while the app was open', () async {
    var time = DateTime(2026);
    UpdateInfo? latest;
    final reminder = UpdateReminder(check: () async => latest, now: () => time);
    expect(await reminder.next(), isNull);
    latest = _update;
    time = time.add(const Duration(minutes: 11));
    expect(await reminder.next(), _update);
  });

  test('without internet it asks again the next time', () async {
    var online = false;
    final reminder = UpdateReminder(
      check: () async => online ? _update : throw Exception('offline'),
    );
    expect(await reminder.next(), isNull);
    online = true;
    expect(await reminder.next(), _update);
  });
}
