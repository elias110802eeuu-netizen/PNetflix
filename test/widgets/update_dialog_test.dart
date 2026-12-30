import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/l10n/app_localizations.dart';
import 'package:playtorriomov/services/updater/app_updater_service.dart';
import 'package:playtorriomov/widgets/updater/update_dialog.dart';

Future<void> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('es'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => UpdateDialog(
              updateInfo: UpdateInfo(
                currentVersion: '2.0.4',
                latestVersion: '2.0.5',
                downloadUrl: 'https://x/a.apk',
                publishedAt: DateTime(2026),
                isMacOS: false,
              ),
            ),
          ),
          child: const Text('abrir'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
}

/// The updater plugin and the app's own channel, played by the test.
class _Phone {
  MockStreamHandlerEventSink? events;
  final calls = <String>[];

  _Phone(WidgetTester tester) {
    UpdateDialog.isAndroidForTest = true;
    addTearDown(() => UpdateDialog.isAndroidForTest = null);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockStreamHandler(
      const EventChannel('sk.fourq.ota_update/stream'),
      MockStreamHandler.inline(
        onListen: (_, sink) {
          calls.add('download');
          events = sink;
        },
      ),
    );
    for (final name in ['sk.fourq.ota_update/method', 'com.pnetflix.app/update']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (call) async {
        calls.add(call.method);
        return call.method == 'install' ? true : null;
      });
    }
  }
}

void main() {
  testWidgets('a download can be canceled, and left with Back', (tester) async {
    final phone = _Phone(tester);
    await _open(tester);
    await tester.tap(find.text('Actualizar'));
    await tester.pump();
    phone.events!.success(['0', '45']);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('45%'), findsOneWidget);

    await tester.tap(find.text('Cancelar'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(UpdateDialog), findsNothing);
    expect(phone.calls, ['download', 'cancel']);

    await _open(tester);
    await tester.tap(find.text('Actualizar'));
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byType(UpdateDialog), findsNothing);
  });

  testWidgets('turning the installer down leaves a way on and a way out', (
    tester,
  ) async {
    final phone = _Phone(tester);
    await _open(tester);
    await tester.tap(find.text('Actualizar'));
    await tester.pump();
    phone.events!.success(['1', '']);
    await tester.pumpAndSettle();

    // Installs what is already there, without downloading it again.
    await tester.tap(find.text('Instalar'));
    await tester.pumpAndSettle();
    expect(phone.calls, ['download', 'install']);

    await tester.tap(find.text('Actualizar más tarde'));
    await tester.pumpAndSettle();
    expect(find.byType(UpdateDialog), findsNothing);
  });

  testWidgets('says the versions, and later closes it', (tester) async {
    await _open(tester);
    expect(find.text('2.0.4  →  2.0.5'), findsOneWidget);
    expect(find.text('Actualizar'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Actualizar más tarde'));
    await tester.pumpAndSettle();
    expect(find.byType(UpdateDialog), findsNothing);
  });
}
