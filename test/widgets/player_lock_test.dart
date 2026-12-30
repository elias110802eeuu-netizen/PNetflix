import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/widgets/player/player_lock.dart';

void main() {
  testWidgets('touches stop at the lock, and only holding it unlocks',
      (tester) async {
    var reached = 0;
    var unlocked = 0;
    await tester.pumpWidget(MaterialApp(
      home: Stack(
        fit: StackFit.expand,
        children: [
          TextButton(onPressed: () => reached++, child: const Text('under')),
          PlayerLock(onUnlock: () => unlocked++),
        ],
      ),
    ));

    await tester.tapAt(const Offset(400, 300));
    await tester.tap(find.byIcon(Icons.lock_rounded));
    expect((reached, unlocked), (0, 0));

    await tester.longPress(find.byIcon(Icons.lock_rounded));
    expect(unlocked, 1);
  });

  testWidgets('the padlock hides and a touch brings it back', (tester) async {
    await tester.pumpWidget(MaterialApp(home: PlayerLock(onUnlock: () {})));
    double opacity() =>
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;
    expect(opacity(), 1);
    await tester.pump(const Duration(seconds: 4));
    expect(opacity(), 0);
    await tester.tapAt(const Offset(400, 100));
    await tester.pump();
    expect(opacity(), 1);
    await tester.pump(const Duration(seconds: 4));
  });
}
