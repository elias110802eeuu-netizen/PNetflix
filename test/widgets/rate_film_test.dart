import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/services/ratings/phone_handoff.dart';
import 'package:playtorriomov/services/tv_mode_service.dart';
import 'package:playtorriomov/widgets/common/open_page.dart';
import 'package:playtorriomov/widgets/ratings/rate_film.dart';
import 'package:qr_flutter/qr_flutter.dart';

void main() {
  final page = Uri.parse('https://letterboxd.com/imdb/tt1392170/');

  Future<void> pumpPage(WidgetTester tester, Widget dialog) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showDialog<void>(context: context, builder: (_) => dialog),
            child: const Text('film page'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('film page'));
  }

  testWidgets('the code goes away once scanned, back to the film', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final handoff = await PhoneHandoff.start(
        page,
        localAddress: InternetAddress.loopbackIPv4,
      );
      await pumpPage(
        tester,
        PhoneCodeDialog(
          page: page,
          title: 'Rate',
          scan: 'Scan',
          start: (_) async => handoff,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(QrImageView), findsOneWidget);

      // The real client: the test binding replaces HttpClient with a fake.
      final socket = await Socket.connect('127.0.0.1', handoff.address.port);
      socket.write(
        'GET ${handoff.address.path} HTTP/1.1\r\n'
        'Host: tv\r\nConnection: close\r\n\r\n',
      );
      await socket.drain<void>();
      await handoff.opened.timeout(const Duration(seconds: 2));
      socket.destroy();
    });
    await tester.pumpAndSettle();
    expect(find.byType(PhoneCodeDialog), findsNothing);
    expect(find.text('film page'), findsOneWidget);
  });

  testWidgets('the offer can be turned down', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => offerRating(context, page, 'A film'),
            child: const Text('film page'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('film page'));
    await tester.pumpAndSettle();
    expect(find.text('A film'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('the code fits a television, also with large text', (
    tester,
  ) async {
    TvModeService.isTv.value = true;
    addTearDown(() => TvModeService.isTv.value = false);
    tester.view
      ..physicalSize = const Size(960, 540)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final handoff = await tester.runAsync(
      () => PhoneHandoff.start(page, localAddress: InternetAddress.loopbackIPv4),
    );
    await pumpPage(
      tester,
      PhoneCodeDialog(
          page: page,
          title: 'Rate',
          scan: 'Scan',
          start: (_) async => handoff!,
        ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(QrImageView), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.runAsync(handoff!.close);
  });
}
