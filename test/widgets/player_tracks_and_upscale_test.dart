import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/l10n/app_localizations.dart';
import 'package:playtorriomov/services/player/tv_upscaler.dart';
import 'package:playtorriomov/widgets/player/player_audio_menu.dart';
import 'package:playtorriomov/widgets/player/player_subtitle_menu.dart';
import 'package:playtorriomov/widgets/player/player_tracks_tabs.dart';
import 'package:playtorriomov/widgets/player/player_transport.dart';
import 'package:playtorriomov/widgets/player/player_upscale_menu.dart';

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('es'),
  home: Scaffold(body: Center(child: child)),
);

class _Tracks extends StatefulWidget {
  const _Tracks();
  @override
  State<_Tracks> createState() => _TracksState();
}

class _TracksState extends State<_Tracks> {
  bool _subs = false;
  final _key = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final tabs = PlayerTracksTabs(
      key: _key,
      showsSubtitles: _subs,
      onChanged: (v) => setState(() => _subs = v),
    );
    if (!_subs) {
      return PlayerAudioMenu(
        tabs: tabs,
        audioTracks: const [PlayerAudioTrack(index: 1, title: 'Español')],
        selectedIndex: 1,
        onTrackSelected: (_) {},
      );
    }
    return PlayerSubtitleMenu(
      tabs: tabs,
      groups: const [],
      embeddedSubtitles: const [],
      selectedEmbeddedIndex: null,
      selectedVariant: null,
      isSubtitleEnabled: false,
      delaySec: 0,
      onSelectVariant: (_) {},
      onSelectEmbedded: (_) {},
      onEnable: () {},
      onDisable: () {},
      onOpenSyncBar: () {},
    );
  }
}

Widget _bar({VoidCallback? onUpscale}) => PlayerTransport(
  position: Duration.zero,
  duration: const Duration(hours: 1),
  volume: 1,
  isMuted: false,
  playbackRate: 1,
  isSubtitlesActive: false,
  isPlaying: true,
  onSeek: (_) {},
  onVolumeChanged: (_) {},
  onToggleMute: () {},
  onPlayPause: () {},
  onOpenTracksMenu: () {},
  onOpenSpeedMenu: () {},
  onOpenAspectMenu: () {},
  onOpenSleepTimerMenu: () {},
  onOpenUpscaleMenu: onUpscale,
);

void main() {
  testWidgets('the tabs swap the audio list for the subtitles', (tester) async {
    await tester.pumpWidget(_app(const _Tracks()));
    expect(find.text('Español'), findsOneWidget);
    await tester.tap(find.text('Subs'));
    await tester.pumpAndSettle();
    expect(find.byType(PlayerSubtitleMenu), findsOneWidget);
    await tester.tap(find.text('Audio'));
    await tester.pumpAndSettle();
    expect(find.text('Español'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the upscaler button is only there when given', (tester) async {
    await tester.pumpWidget(_app(_bar()));
    expect(find.byType(UpscaleIcon), findsNothing);
    var taps = 0;
    await tester.pumpWidget(_app(_bar(onUpscale: () => taps++)));
    await tester.tap(find.byType(UpscaleIcon));
    expect(taps, 1);
  });

  testWidgets('the upscaler menu reports the level picked', (tester) async {
    TvUpscale? picked;
    await tester.pumpWidget(
      _app(
        PlayerUpscaleMenu(
          levels: const [TvUpscale.off, TvUpscale.to2k],
          selected: TvUpscale.to2k,
          onSelected: (l) => picked = l,
        ),
      ),
    );
    await tester.tap(find.text('Apagado'));
    expect(picked, TvUpscale.off);
  });

  test('a level never asks for more than the screen has', () {
    const hd = Size(1920, 1080), uhd = Size(3840, 2160);
    expect(TvUpscaler.levelsFor(hd), [TvUpscale.off, TvUpscale.to2k]);
    expect(TvUpscaler.heightFor(TvUpscale.to4k, hd), 1080);
    expect(TvUpscaler.levelsFor(uhd), TvUpscale.values);
    expect(TvUpscaler.heightFor(TvUpscale.to2k, uhd), 1440);
    expect(TvUpscaler.heightFor(TvUpscale.to4k, uhd), 2160);
  });
}
