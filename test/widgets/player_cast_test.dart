import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/l10n/app_localizations_en.dart';
import 'package:playtorriomov/services/cast/airplay/hap.dart';
import 'package:playtorriomov/services/cast/cast_discovery.dart';
import 'package:playtorriomov/services/cast/cast_models.dart';
import 'package:playtorriomov/models/subtitle/subtitle_model.dart';
import 'package:playtorriomov/services/subtitles/subtitle_parser.dart';
import 'package:playtorriomov/widgets/player/player_cast_options.dart';
import 'package:playtorriomov/widgets/player/player_cast_page.dart';
import 'package:playtorriomov/widgets/player/player_cast_sheet.dart';

class _Session extends CastSession {
  final List<String> orders = [];
  @override
  String get receiverName => 'Salón';
  @override
  Future<void> play() async => orders.add('play');
  @override
  Future<void> pause() async => orders.add('pause');
  @override
  Future<void> seek(Duration position) async =>
      orders.add('seek ${position.inSeconds}');
  @override
  Future<void> changeVolume(double step) async => orders.add('volume $step');
  @override
  Future<void> stop() async => orders.add('stop');
}

class _Receiver implements CastReceiver {
  final Object result;
  _Receiver(this.result);
  @override
  String get id => 'tv';
  @override
  String get name => 'Salón';
  @override
  CastKind get kind => CastKind.dlna;
  @override
  Future<CastSession> play(CastMedia media, {CodePrompt? askCode}) async =>
      result is CastSession ? result as CastSession : throw result;
}

class _Slow implements CastReceiver {
  final Future<CastSession> answer;
  _Slow(this.answer);
  @override
  String get id => 'tv';
  @override
  String get name => 'Salón';
  @override
  CastKind get kind => CastKind.airPlay;
  @override
  Future<CastSession> play(CastMedia media, {CodePrompt? askCode}) => answer;
}

/// Wants a code, and finds none right.
class _Coded implements CastReceiver {
  String? code;
  @override
  String get id => 'atv';
  @override
  String get name => 'Recámara';
  @override
  CastKind get kind => CastKind.airPlay;
  @override
  Future<CastSession> play(CastMedia media, {CodePrompt? askCode}) async {
    code = await askCode!(name);
    throw const HapRefused(2);
  }
}

class _Discovery extends CastDiscovery {
  final CastReceiver receiver;
  bool isStopped = false;
  _Discovery(this.receiver);
  @override
  void start() => receivers.value = [receiver];
  @override
  void stop() => isStopped = true;
}

void main() {
  final l10n = AppLocalizationsEn();
  const media = CastMedia(url: 'https://x.test/a.mp4', title: 'Film');

  Future<List<Object?>> open(WidgetTester tester, Widget Function() page) async {
    final results = <Object?>[];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => results.add(await Navigator.push<Object>(
                context, MaterialPageRoute(builder: (_) => page()))),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    return results;
  }

  testWidgets('a screen is found, chosen and handed back', (tester) async {
    final session = _Session();
    final discovery = _Discovery(_Receiver(session));
    final results = await open(tester,
        () => Scaffold(body: PlayerCastSheet(media: media, discovery: discovery)));
    await tester.tap(find.text('Salón'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(results.single, session);
    expect(discovery.isStopped, isTrue);
  });

  testWidgets('a code is asked for, and what is typed reaches the receiver',
      (tester) async {
    final receiver = _Coded();
    await open(
        tester,
        () => Scaffold(
            body: PlayerCastSheet(
                media: media, discovery: _Discovery(receiver))));
    await tester.tap(find.text('Recámara'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50),
        EnginePhase.sendSemanticsUpdate, const Duration(seconds: 1))
        .then((_) {}, onError: (Object _) {});
    expect(find.text(l10n.castCodeTitle('Recámara')), findsOneWidget);
    await tester.enterText(find.byType(TextField), '12 34');
    await tester.tap(find.text(l10n.castCodeDone));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(receiver.code, '1234');
    expect(find.text(l10n.castCodeWrong), findsOneWidget);
  });

  testWidgets('a format it does not take is explained, and it can be retried',
      (tester) async {
    final discovery = _Discovery(_Receiver(const CastUnsupported('x')));
    await open(tester,
        () => Scaffold(body: PlayerCastSheet(media: media, discovery: discovery)));
    await tester.tap(find.text('Salón'));
    await tester.pump();
    expect(find.text(l10n.castUnsupported), findsOneWidget);
    expect(tester.widget<ListTile>(find.widgetWithText(ListTile, 'Salón')).onTap,
        isNotNull);
  });

  testWidgets('the player here stops while the screen loads, not after',
      (tester) async {
    final answer = Completer<CastSession>();
    final said = <String>[];
    await open(
        tester,
        () => Scaffold(
            body: PlayerCastSheet(
                media: media,
                discovery: _Discovery(_Slow(answer.future)),
                onSending: () => said.add('silent'),
                onNotSent: () => said.add('goes on'))));
    await tester.tap(find.text('Salón'));
    await tester.pump();
    expect(said, ['silent']);
    answer.completeError(const CastStalled('loading; 0.m4s 200 44MB 13.0s'));
    await tester.pump();
    await tester.pump();
    expect(said, ['silent', 'goes on']);
    expect(find.text(l10n.castStalled), findsOneWidget);
    expect(find.textContaining('13.0s'), findsOneWidget);
  });

  testWidgets('the remote control drives the screen and stops it on leaving',
      (tester) async {
    final session = _Session()
      ..progress.value = const CastProgress(
        position: Duration(seconds: 5),
        duration: Duration(minutes: 90),
      );
    final results = await open(
        tester, () => PlayerCastPage(session: session, media: media));
    expect(find.text(l10n.castPlayingOn('Salón')), findsOneWidget);
    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.tap(find.byIcon(Icons.replay_10_rounded));
    await tester.tap(find.byIcon(Icons.forward_10_rounded));
    await tester.tap(find.byIcon(Icons.volume_up_rounded));
    expect(session.orders, ['pause', 'seek 0', 'seek 15', 'volume 0.05']);

    await tester.tap(find.text(l10n.playerCastStop));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(session.orders.last, 'stop');
    expect(results.single, const Duration(seconds: 5));
  });

  testWidgets('when it ends over there, this closes without an order',
      (tester) async {
    final session = _Session();
    final results = await open(
        tester, () => PlayerCastPage(session: session, media: media));
    session.isEnded.value = true;
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(session.orders, isEmpty);
    expect(results, hasLength(1));
  });

  testWidgets('sound and subtitles are chosen together', (tester) async {
    SubtitleVariant variant(String title) => SubtitleVariant(
          providerName: 'p',
          language: 'Spanish',
          title: title,
          downloadUrl: '',
          format: 'srt',
        );
    final read = <String>[];
    final results = await open(
      tester,
      () => CastOptionsDialog(
        media: media,
        playableAudio: const [1, 3],
        chosenAudio: 1,
        options: CastOptions(
          audio: const [
            (number: 1, title: 'Italian'),
            (number: 2, title: 'DTS'),
            (number: 3, title: 'Castellano'),
          ],
          subtitles: () => [
            SubtitleLanguageGroup(
              language: 'Spanish',
              variants: [variant('one'), variant('two')],
            ),
          ],
          read: (v) async {
            read.add(v.title);
            return const [SubCue(start: 0, end: 1, text: 'hola')];
          },
        ),
      ),
    );
    await tester.tap(find.text('Italian'));
    await tester.pumpAndSettle();
    expect(find.text('DTS'), findsNothing);
    await tester.tap(find.text('Castellano').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pump();
    expect(find.text('+0.10 s'), findsOneWidget);
    await tester.tap(find.text(l10n.playerSubtitleOff));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Spanish').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(l10n.castSubtitlesTop));
    await tester.tap(find.text(l10n.castSubtitlesTop));
    await tester.tap(find.text(l10n.castApply));
    await tester.pumpAndSettle();
    final chosen =
        results.single as ({CastMedia media, SubtitleVariant? variant});
    expect(read, ['one']);
    expect(chosen.media.audioTrack, 3);
    expect(chosen.media.audioDelay, const Duration(milliseconds: 100));
    expect(chosen.media.subtitles!.isOnTop, isTrue);
    expect(chosen.media.title, media.title);
  });
}
