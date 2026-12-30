import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/player/player_brightness.dart';
import 'package:playtorriomov/services/player/swipe_level.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a swipe pauses at 100% and then goes past it, up to the limit', () {
    const swipe = SwipeLevel(start: 0.8, max: 2.5);
    expect(swipe.after(0, 400), 0.8);
    expect(swipe.after(-100, 400), closeTo(0.425, 0.001));
    expect(swipe.after(70, 400), 1, reason: 'held at the normal maximum');
    expect(swipe.after(200, 400), closeTo(1.43, 0.001));
    expect(swipe.after(4000, 400), 2.5);
    expect(swipe.after(-4000, 400), 0);
  });

  test('from past 100% there is no pause on the way down', () {
    const swipe = SwipeLevel(start: 1.5, max: 2);
    expect(swipe.after(-100, 400), closeTo(1.125, 0.001));
  });

  group('brightness', () {
    const channel = MethodChannel('com.pnetflix.app/brightness');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.iOS);
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      messenger.setMockMethodCallHandler(channel, null);
    });

    test('Android gets its automatic brightness back, not a number', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final sent = <double>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'get') return 0.4;
        sent.add(call.arguments as double);
        return null;
      });
      final brightness = PlayerBrightness();
      await brightness.start();
      brightness.set(0.7);
      brightness.release();
      await pumpEventQueue();
      expect(sent, [0.7, -1]);
    });

    test('leaving before the screen answers is harmless', () async {
      messenger.setMockMethodCallHandler(channel, (_) async => 0.4);
      final brightness = PlayerBrightness();
      final started = brightness.start();
      brightness.dispose();
      await started;
    });

    test('drives the screen, lifts the picture past it, and gives it back',
        () async {
      var screen = 0.4;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'get') return screen;
        screen = call.arguments as double;
        return null;
      });
      final brightness = PlayerBrightness();
      await brightness.start();
      expect(brightness.level.value, 0.4);

      brightness.set(0.7);
      await pumpEventQueue();
      expect(screen, 0.7);
      expect(brightness.filterFor(0.7), isNull);

      brightness.set(1.8);
      await pumpEventQueue();
      expect(screen, 1);
      expect(brightness.filterFor(1.8), isNotNull);

      brightness.dispose();
      await pumpEventQueue();
      expect(screen, 0.4);
    });

    test('without a screen to drive, the picture does the dimming', () async {
      final brightness = PlayerBrightness();
      await brightness.start();
      expect(brightness.level.value, 1);
      expect(brightness.filterFor(1), isNull);
      expect(brightness.filterFor(0.5), isNotNull);
      brightness.dispose();
    });
  });
}
