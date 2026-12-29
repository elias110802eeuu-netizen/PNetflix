import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/models/iptv/m3u_models.dart';
import 'package:playtorriomov/services/iptv/hardcoded_channels.dart';
import 'package:playtorriomov/services/iptv/iptv_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

M3uPlaylist _playlist(List<M3uChannel> channels) => M3uPlaylist(
      id: 'p',
      name: 'Mine',
      sourceUrl: null,
      addedAt: 0,
      updatedAt: 0,
      channels: channels,
    );

/// A channel tile resolves against the user's own playlists and accounts.
void main() {
  final channel = HardcodedChannels.byId('la1')!;
  final controller = IptvController.instance;
  late HttpServer server;

  setUp(() async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      // A minimal MPEG-TS body: a sync byte every 188 bytes.
      final body = List<int>.generate(188 * 200, (i) => i % 188 == 0 ? 0x47 : 0);
      request.response.headers.contentType = ContentType('video', 'mp2t');
      request.response.add(body);
      await request.response.close();
    });
    controller.verified = const [];
  });

  tearDown(() async {
    controller.stopChannelSearch();
    controller.m3uPlaylists = const [];
    await server.close(force: true);
  });

  test('a matching playlist entry becomes a playable hit', () async {
    final url = 'http://127.0.0.1:${server.port}/la1.ts';
    controller.m3uPlaylists = [
      _playlist([
        M3uChannel(name: 'ES | LA 1 HD', url: url),
        M3uChannel(name: 'Something else', url: '$url?other'),
      ]),
    ];
    await controller.openHardcodedChannel(channel);
    expect(controller.channelResults.map((h) => h.streamUrl), [url]);
    expect(controller.channelIsRunning, isFalse);
  });

  test('with nothing added the search ends and says so', () async {
    controller.m3uPlaylists = const [];
    await controller.openHardcodedChannel(channel);
    expect(controller.channelResults, isEmpty);
    expect(controller.channelIsRunning, isFalse);
    expect(controller.channelStatus, contains('not in your playlists'));
  });
}
