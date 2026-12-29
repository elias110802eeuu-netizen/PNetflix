import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/models/iptv/m3u_models.dart';
import 'package:playtorriomov/services/iptv/iptv_controller.dart';
import 'package:playtorriomov/services/iptv/m3u_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'pt_iptv_m3u_playlists_v1';

M3uPlaylist _playlist(String id, {String? url, int channels = 1}) =>
    M3uPlaylist(
      id: id,
      name: id,
      sourceUrl: url,
      addedAt: 1,
      updatedAt: 1,
      channels: [
        for (var i = 0; i < channels; i++)
          M3uChannel(name: '$id-$i', url: 'https://example.com/$id/$i'),
      ],
    );

void main() {
  late Directory temp;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    temp = await Directory.systemTemp.createTemp('m3u_store');
    M3uStore.directoryOverride = () async => temp;
    M3uStore.resetForTest();
  });

  tearDown(() async {
    M3uStore.directoryOverride = null;
    M3uStore.resetForTest();
    await temp.delete(recursive: true);
  });

  Future<String> stored() async =>
      (await SharedPreferences.getInstance()).getString(_key)!;

  test('channels of a playlist with an address stay out of preferences',
      () async {
    await M3uStore.saveAll([_playlist('a', url: 'https://x/a.m3u')]);
    expect(await stored(), isNot(contains('a-0')));

    M3uStore.resetForTest();
    final loaded = await M3uStore.loadAll();
    expect(loaded.single.channels.single.name, 'a-0');
  });

  test('an uploaded playlist keeps its channels where a backup sees them',
      () async {
    await M3uStore.saveAll([_playlist('up')]);
    expect(await stored(), contains('up-0'));
    expect((await M3uStore.loadAll()).single.channels, hasLength(1));
  });

  test('the old format is moved over without losing anything', () async {
    SharedPreferences.setMockInitialValues({
      _key: jsonEncode([
        _playlist('a', url: 'https://x/a.m3u', channels: 3).toJson(),
        _playlist('up').toJson(),
      ]),
    });
    expect((await M3uStore.loadAll()).first.channels, hasLength(3));
    expect(await stored(), isNot(contains('a-0')));
    M3uStore.resetForTest();
    final again = await M3uStore.loadAll();
    expect(again.map((p) => p.channels.length), [3, 1]);
  });

  test('deleting a playlist deletes its file', () async {
    final keep = _playlist('a', url: 'https://x/a.m3u');
    await M3uStore.saveAll([keep, _playlist('b', url: 'https://x/b.m3u')]);
    expect(temp.listSync(), hasLength(2));
    await M3uStore.saveAll([keep]);
    expect(temp.listSync().single.path, endsWith('a.json'));
  });

  test('channels stay in preferences when the file cannot be written',
      () async {
    final blocker = File('${temp.path}/not_a_folder')..writeAsStringSync('');
    M3uStore.directoryOverride = () async => Directory(blocker.path);
    await M3uStore.saveAll([_playlist('a', url: 'https://x/a.m3u')]);
    expect(await stored(), contains('a-0'));
  });

  test('a restored playlist with no channels is downloaded again', () async {
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response
          .write('#EXTM3U\n#EXTINF:-1,Canal\nhttps://example.com/c.m3u8\n');
      await request.response.close();
    });
    final controller = IptvController.instance;
    addTearDown(() => controller.m3uPlaylists = const []);
    controller.m3uPlaylists = [
      _playlist('r', url: 'http://127.0.0.1:${server.port}/', channels: 0),
    ];
    await controller.refillEmptyPlaylists();
    expect(controller.m3uPlaylists.single.channels.single.name, 'Canal');
  });
}
