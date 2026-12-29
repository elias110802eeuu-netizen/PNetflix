import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/models/iptv/iptv_models.dart';
import 'package:playtorriomov/services/iptv/iptv_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Refreshing Live TV re-checks the saved accounts. One that does not answer
/// used to be dropped and the shorter list saved, so a pull to refresh with no
/// connection deleted every login the user had typed in.
void main() {
  test('an account that does not answer is kept', () async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    final controller = IptvController.instance;
    addTearDown(() => controller.verified = const []);
    controller.verified = const [
      VerifiedPortal(
        portal: IptvPortal(
          url: 'http://127.0.0.1:1',
          username: 'u',
          password: 'p',
          source: 'Manual',
        ),
        name: 'Mine',
        expiry: '',
        maxConnections: '1',
        activeConnections: '0',
      ),
    ];
    await controller.runVerification();
    expect(controller.verified.single.name, 'Mine');
  });
}
