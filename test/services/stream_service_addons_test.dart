import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/addon/addon_manager.dart';
import 'package:playtorriomov/services/anime/anime_stream_service.dart';
import 'package:playtorriomov/services/p2p/p2p_settings_service.dart';
import 'package:playtorriomov/services/stream/stream_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Streams come from installed addons and nowhere else. These run against a
/// loopback server, so they check the real request and need no network.
void main() {
  late HttpServer server;
  late List<String> requests;
  late Map<String, List<Map<String, Object?>>> answers;
  Completer<void>? hold;

  Map<String, Object?> addon(String name, List<String> types) => {
        'baseUrl': 'http://127.0.0.1:${server.port}/$name',
        'enabled': true,
        'manifest': {
          'id': name,
          'name': name,
          'version': '1.0.0',
          'resources': ['stream'],
          'types': types,
          'catalogs': <Object>[],
        },
      };

  Future<void> install(List<Map<String, Object?>> addons) async {
    SharedPreferences.setMockInitialValues({
      'installed_addons_v4': jsonEncode(addons),
    });
    AddonManager.instance.resetForTest();
    await AddonManager.instance.initialize();
  }

  setUp(() async {
    HttpOverrides.global = null;
    requests = [];
    answers = {};
    hold = null;
    P2pSettingsService.isP2pEnabled.value = true;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = Uri.decodeComponent(request.uri.path);
      requests.add(path);
      await hold?.future;
      request.response.add(utf8.encode(
        jsonEncode({'streams': answers[path.split('/')[1]] ?? const []}),
      ));
      await request.response.close();
    });
  });

  tearDown(() async {
    await server.close(force: true);
    AddonManager.instance.resetForTest();
  });

  test('accents survive an addon that does not name its encoding', () async {
    await install([addon('a', ['movie'])]);
    answers['a'] = [
      {'name': 'Español 🇲🇽', 'url': 'https://x.test/1'},
    ];
    final found =
        await StreamService.fetchStreams(type: 'movie', id: 'tt1', title: 'Any')
            .toList();
    expect(found.single.name, 'Español 🇲🇽');
  });

  test('a web page or an empty link is not something to watch', () async {
    await install([addon('a', ['movie'])]);
    answers['a'] = [
      {'name': 'page', 'externalUrl': 'https://x.test/page'},
      {'name': 'empty', 'url': ''},
    ];
    expect(await StreamService.isAvailable(type: 'movie', id: 'tt1'), isFalse);
    answers['a'] = [
      {'name': 'file', 'url': 'https://x.test/1.mp4'},
    ];
    expect(await StreamService.isAvailable(type: 'movie', id: 'tt1'), isTrue);
  });

  test('with no addons a search closes empty and asks nobody', () async {
    await install([]);
    final found = await StreamService.fetchStreams(
      type: 'movie',
      id: 'tt1',
      title: 'Any',
    ).toList();
    expect(found, isEmpty);
    expect(requests, isEmpty);
    expect(StreamService.hasStreamAddons, isFalse);
  });

  test('merges addons and drops a release both of them list', () async {
    await install([
      addon('one', ['movie']),
      addon('two', ['movie']),
    ]);
    answers['one'] = [
      {'name': 'a', 'url': 'https://example.com/a.mp4'},
    ];
    answers['two'] = [
      {'name': 'a', 'url': 'https://example.com/a.mp4'},
      {'name': 'b', 'url': 'https://example.com/b.mp4'},
    ];
    final found = await StreamService.fetchStreams(
      type: 'movie',
      id: 'tt1',
      title: 'Any',
    ).toList();
    expect(found.map((s) => s.url).toSet(), {
      'https://example.com/a.mp4',
      'https://example.com/b.mp4',
    });
    expect(found, hasLength(2));
  });

  test('the P2P switch filters torrents an addon returns', () async {
    P2pSettingsService.isP2pEnabled.value = false;
    await install([
      addon('one', ['movie']),
    ]);
    answers['one'] = [
      {'name': 't', 'infoHash': 'a' * 40},
      {'name': 'h', 'url': 'https://example.com/a.mp4'},
    ];
    final found = await StreamService.fetchStreams(
      type: 'movie',
      id: 'tt1',
      title: 'Any',
    ).toList();
    expect(found.single.url, 'https://example.com/a.mp4');
  });

  test('each addon is asked once, with a type it declares', () async {
    await install([
      addon('one', ['series']),
      addon('two', ['anime']),
      addon('three', ['tv']),
    ]);
    await StreamService.fetchStreamsForTypes(
      types: ['series', 'anime'],
      id: 'kitsu:7:2',
    ).toList();
    expect(
      requests,
      unorderedEquals([
        '/one/stream/series/kitsu:7:2.json',
        '/two/stream/anime/kitsu:7:2.json',
      ]),
    );
  });

  test('a target addon is asked alone, a missing one falls back', () async {
    await install([
      addon('one', ['movie']),
      addon('two', ['movie']),
    ]);
    Future<void> ask(String target) => StreamService.fetchStreamsForTargetAddon(
          targetAddonName: target,
          type: 'movie',
          id: 'tt1',
          title: 'Any',
        ).toList();
    await ask('Two');
    expect(requests, ['/two/stream/movie/tt1.json']);
    requests.clear();
    await ask('PlayTorrioHTTP');
    expect(requests, hasLength(2));
  });

  test('leaving mid-search emits nothing afterwards', () async {
    hold = Completer<void>();
    await install([
      addon('one', ['movie']),
    ]);
    answers['one'] = [
      {'name': 'a', 'url': 'https://example.com/a.mp4'},
    ];
    var emitted = 0;
    final sub = StreamService.fetchStreams(
      type: 'movie',
      id: 'tt1',
      title: 'Any',
    ).listen((_) => emitted++);
    while (requests.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await sub.cancel();
    hold!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(emitted, 0);
  });

  test('anime ids', () {
    expect(AnimeStreamService.parseAnimeId('anilist:21:5'), 21);
    expect(AnimeStreamService.parseAnimeId('anilist:-9'), -9);
    expect(AnimeStreamService.parseAnimeId('tt21:1:5'), isNull);
    expect(AnimeStreamService.addonId(12, 5), 'kitsu:12:5');
    expect(AnimeStreamService.addonId(12, 1, isMovie: true), 'kitsu:12');
  });

  test('a Kitsu title goes out under its own id', () async {
    await install([
      addon('one', ['series']),
    ]);
    await AnimeStreamService.instance
        .streamsForId(id: 'anilist:-12:3', episodeNumber: 3)
        .toList();
    expect(requests, ['/one/stream/series/kitsu:12:3.json']);
  });
}
