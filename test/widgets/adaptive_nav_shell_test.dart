// test/widgets/adaptive_nav_shell_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playtorriomov/app_info.dart';
import 'package:playtorriomov/utils/hub_controller.dart';
import 'package:playtorriomov/widgets/common/adaptive_nav_shell.dart';
import 'package:playtorriomov/widgets/common/nested_navigator.dart';
import 'package:playtorriomov/widgets/common/top_bar.dart';

Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void setSurfaceWidth(WidgetTester tester, double width) {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  setUp(() {
    HubController.instance.setMediaSection('movies');
  });

  group('AdaptiveNavShell', () {
    for (final width in [400.0, 700.0, 1200.0]) {
      testWidgets('the sections sit above the content at $width',
          (tester) async {
        setSurfaceWidth(tester, width);
        await tester.pumpWidget(wrap(const AdaptiveNavShell(
          child: SizedBox.expand(key: Key('content')),
        )));
        await tester.pumpAndSettle();

        expect(find.byType(TopBar), findsOneWidget);
        final content = tester.getRect(find.byKey(const Key('content')));
        expect(tester.getBottomLeft(find.text('Films')).dy,
            lessThanOrEqualTo(content.top));
        expect(content.bottom, 800, reason: 'nothing is drawn at the bottom');
      });
    }

    testWidgets('the menu shows only with somewhere for Settings to go',
        (tester) async {
      setSurfaceWidth(tester, 400);
      await tester.pumpWidget(wrap(const AdaptiveNavShell(child: SizedBox.shrink())));
      expect(find.byIcon(Icons.menu_rounded), findsNothing);
      await tester.pumpWidget(wrap(AdaptiveNavShell(
        onSettingsTap: () {},
        child: const SizedBox.shrink(),
      )));
      expect(find.byIcon(Icons.menu_rounded), findsOneWidget);
    });

    testWidgets('mobile top bar hides search icon when onSearchTap is null', (tester) async {
      setSurfaceWidth(tester, 400);
      await tester.pumpWidget(wrap(const AdaptiveNavShell(child: SizedBox.shrink())));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.search_rounded), findsNothing);
    });

    testWidgets('mobile top bar shows search icon and calls onSearchTap', (tester) async {
      setSurfaceWidth(tester, 400);
      var tapped = false;
      await tester.pumpWidget(wrap(AdaptiveNavShell(
        onSearchTap: () => tapped = true,
        child: const SizedBox.shrink(),
      )));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.search_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.search_rounded));
      await tester.pump();
      expect(tapped, true);
    });

    testWidgets(
        'the menu sits at the same distance from the top-right corner on every tier',
        (tester) async {
      // Regression test for the icon drifting between tiers: same window
      // width for the "top" measurement is irrelevant since both tiers
      // right-align, so this checks the icon's offset from its own bar's
      // top-right corner, which must be identical everywhere since TopBar
      // is now one shared definition.
      Future<Offset> menuOffsetFromTopRight(double width) async {
        setSurfaceWidth(tester, width);
        await tester.pumpWidget(wrap(AdaptiveNavShell(
          onSettingsTap: () {},
          child: const SizedBox.shrink(),
        )));
        await tester.pumpAndSettle();

        final iconTopLeft = tester.getTopLeft(find.byIcon(Icons.menu_rounded));
        final iconSize = tester.getSize(find.byIcon(Icons.menu_rounded));
        final barTopRight = tester.getTopRight(find.byType(TopBar));
        return Offset(
          barTopRight.dx - (iconTopLeft.dx + iconSize.width),
          iconTopLeft.dy,
        );
      }

      final mobileOffset = await menuOffsetFromTopRight(400);
      final tabletOffset = await menuOffsetFromTopRight(700);
      final desktopOffset = await menuOffsetFromTopRight(1200);

      expect(mobileOffset, tabletOffset);
      expect(mobileOffset, desktopOffset);
    });

    group('one-row top bar (tablet and desktop)', () {
      // The sections used to be a second bar under the top bar. They sit in
      // the top bar's own row now, between the logo and Settings.
      Future<void> pumpShell(WidgetTester tester, double width,
          {double textScale = 1.0}) async {
        setSurfaceWidth(tester, width);
        await tester.pumpWidget(MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: AdaptiveNavShell(
              onSettingsTap: () {},
              child: const SizedBox.expand(key: Key('content')),
            ),
          ),
        ));
        await tester.pumpAndSettle();
      }

      for (final width in [700.0, 1200.0]) {
        testWidgets('at $width the content starts right under one 56px bar',
            (tester) async {
          await pumpShell(tester, width);

          expect(tester.getSize(find.byType(TopBar)).height, TopBar.sharedHeight);
          expect(tester.getTopLeft(find.byKey(const Key('content'))).dy,
              TopBar.sharedHeight,
              reason: 'no second bar between the top bar and the content');
        });

        testWidgets('at $width sections and the menu share the logo row',
            (tester) async {
          await pumpShell(tester, width);

          final barCenter = tester.getCenter(find.byType(TopBar)).dy;
          for (final finder in [
            find.text('Films'),
            find.text('Streaming'),
            find.byIcon(Icons.menu_rounded),
          ]) {
            expect((tester.getCenter(finder).dy - barCenter).abs(), lessThan(8));
          }
        });
      }

      testWidgets('the wordmark gives way on a tablet, and shows on desktop',
          (tester) async {
        await pumpShell(tester, 700);
        expect(find.text(AppInfo.name), findsNothing);
        expect(find.text('Films'), findsOneWidget);

        await pumpShell(tester, 1200);
        expect(find.text(AppInfo.name), findsOneWidget);
      });

      for (final width in [600.0, 700.0, 760.0, 900.0, 1280.0, 1920.0]) {
        testWidgets('does not overflow at $width, at normal and 3x text scale',
            (tester) async {
          await pumpShell(tester, width);
          expect(tester.takeException(), isNull);

          await pumpShell(tester, width, textScale: 3.0);
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('a remote can walk the sections and pick one',
          (tester) async {
        // D-pad: arrows move focus, select activates. Nothing here is
        // pointer-only.
        await pumpShell(tester, 1200);

        Focus.of(tester.element(find.text('Films'))).requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(HubController.instance.mediaSection, 'series');
      });
    });

    testWidgets('renders the provided child', (tester) async {
      setSurfaceWidth(tester, 1200);
      await tester.pumpWidget(wrap(const AdaptiveNavShell(child: Text('hub content'))));
      await tester.pumpAndSettle();

      expect(find.text('hub content'), findsOneWidget);
    });

    testWidgets(
        'the section row survives a page pushed through the nested navigator on desktop',
        (tester) async {
      // Regression test: the section bar used to live inside the hub content
      // that NestedNavigator wraps, so pushing a page there (Details,
      // Search, ...) covered the whole content area including the bar.
      // It now lives in AdaptiveNavShell, outside NestedNavigator's scope.
      setSurfaceWidth(tester, 1200);
      late BuildContext hubContentContext;
      await tester.pumpWidget(wrap(AdaptiveNavShell(
        child: NestedNavigator(
          child: Builder(
            builder: (context) {
              hubContentContext = context;
              return const Text('hub content');
            },
          ),
        ),
      )));
      await tester.pumpAndSettle();

      expect(find.text('Films'), findsOneWidget);
      expect(find.text('hub content'), findsOneWidget);

      Navigator.of(hubContentContext).push(MaterialPageRoute<void>(
        builder: (_) => const Text('pushed details page'),
      ));
      await tester.pumpAndSettle();

      expect(find.text('pushed details page'), findsOneWidget);
      expect(find.text('hub content'), findsNothing);
      expect(find.text('Films'), findsOneWidget,
          reason: 'the section row must stay visible above pushed pages');
    });
  });
}
