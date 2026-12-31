import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/agreement.dart';
import 'package:lakes/depth_screen.dart';
import 'package:lakes/help_page.dart';
import 'package:lakes/lake.dart';
import 'package:lakes/level.dart';
import 'package:lakes/strings.dart' as strings;
import 'package:lakes/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'fixtures.dart';

void main() {
  late Lake lake;
  late DateTime now;
  late List<Completer<SavedLevel?>> lookups;

  setUp(() {
    lake = lakeOf([
      [1400, 1500],
    ]);
    now = noon;
    lookups = [];
  });

  Future<void> show(
    WidgetTester tester, {
    SavedLevel? saved,
    SavedLevel? gauge,
    ThemeData? theme,
    FakeAccessibilityFeatures features = const FakeAccessibilityFeatures(),
  }) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue = features;
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? darkTheme,
        home: DepthScreen(
          keepScreenOn: ValueNotifier(false),
          lake: lake,
          lakes: const [],
          onOpenLake: (_) {},
          location: const Stream.empty(),
          compass: const Stream.empty(),
          savedLevel: saved,
          onLevelChanged: (_) {},
          savedGaugeLevel: gauge,
          fetchGaugeLevel: () {
            lookups.add(Completer());
            return lookups.last.future;
          },
          onGaugeLevelChanged: (_) {},
          now: () => now,
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> answer(WidgetTester tester, SavedLevel? level) async {
    lookups.last.complete(level);
    await tester.pump();
    await tester.pump();
  }

  final anchor = find.byIcon(Icons.anchor);
  final badge = find.byIcon(Icons.priority_high);

  Color colorOf(WidgetTester tester) => tester
      .widget<RichText>(
        find.descendant(of: anchor, matching: find.byType(RichText)),
      )
      .text
      .style!
      .color!;

  /// The colors of 4 seconds, 20 to a second.
  Future<List<Color>> watch(WidgetTester tester) async {
    final seen = <Color>[];
    for (var frame = 0; frame < 80; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
      seen.add(colorOf(tester));
    }
    return seen;
  }

  double contrast(Color a, Color b) {
    final (la, lb) = (a.computeLuminance(), b.computeLuminance());
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
  }

  Future<void> expectCalm(WidgetTester tester) async {
    final colors = darkTheme.colorScheme;
    expect((await watch(tester)).toSet(), {colors.onSurface});
    expect(badge, findsNothing);
    expect(find.byTooltip('Water level'), findsOneWidget);
    expect(find.byTooltip('Water level needed'), findsNothing);
  }

  void expectAlarmed() {
    expect(badge, findsOneWidget);
    expect(find.byTooltip('Water level needed'), findsOneWidget);
    expect(find.byTooltip('Water level'), findsNothing);
  }

  final gauge = SavedLevel(4860, LevelSource.usgs, noon);
  final typed = SavedLevel(4861, LevelSource.typed, noon);

  for (final (name, theme) in [('light', lightTheme), ('dark', darkTheme)]) {
    testWidgets('pulses slowly without a level in the $name theme', (
      tester,
    ) async {
      await show(tester, theme: theme);
      await answer(tester, null);
      expectAlarmed();
      final colors = theme.colorScheme;
      final seen = await watch(tester);
      double level(Color color) => contrast(color, colors.error);
      final (first, last) = (colors.onSurface, colors.error);
      expect(seen.map(level).reduce(max), closeTo(level(first), 0.2));
      expect(seen.map(level).reduce(min), closeTo(1, 0.1));
      // From one time at the error color to the next.
      final ends = [
        for (var i = 1; i < seen.length - 1; i++)
          if (level(seen[i]) < level(seen[i - 1]) &&
              level(seen[i]) <= level(seen[i + 1]))
            i,
      ];
      expect(ends, hasLength(greaterThanOrEqualTo(2)));
      expect((ends[1] - ends[0]) * 50, inInclusiveRange(1500, 2000));

      // Told apart by brightness, and both stand out.
      expect(contrast(first, last), greaterThan(1.24));
      for (final color in [first, last]) {
        expect(contrast(color, colors.surface), greaterThan(4.5));
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final (name, features) in const [
    ('Android', FakeAccessibilityFeatures(disableAnimations: true)),
    ('an iPhone', FakeAccessibilityFeatures(reduceMotion: true)),
  ]) {
    testWidgets('holds the error color where $name leaves out motion', (
      tester,
    ) async {
      await show(tester, features: features);
      await answer(tester, null);
      expectAlarmed();
      expect((await watch(tester)).toSet(), {darkTheme.colorScheme.error});
      expect(tester.hasRunningAnimations, isFalse);
    });
  }

  testWidgets('waits for the lookup, and stops for its level', (tester) async {
    await show(tester);
    await expectCalm(tester);
    await answer(tester, gauge);
    await expectCalm(tester);
  });

  for (final (name, saved, savedGauge) in [
    ('a typed level', typed, null),
    ('an old gauge level', null, gauge),
  ]) {
    testWidgets('is calm with $name when the lookup fails', (tester) async {
      now = noon.add(const Duration(days: 6));
      await show(tester, saved: saved, gauge: savedGauge);
      await answer(tester, null);
      await expectCalm(tester);
    });
  }

  testWidgets('starts as the last level ends, and stops for a typed one', (
    tester,
  ) async {
    await show(tester, gauge: gauge);
    await answer(tester, gauge);
    await expectCalm(tester);
    now = noon.add(const Duration(days: 8));
    await tester.pump(const Duration(seconds: 1));
    expectAlarmed();

    await tester.pump(const Duration(seconds: 1));
    // Still, as no level is in yet.
    expectAlarmed();
    await tester.enterText(find.byType(TextField), '4865');
    await tester.pump(typingPause);
    await expectCalm(tester);
  });

  testWidgets('goes on through the next lookup', (tester) async {
    await show(tester);
    await answer(tester, null);
    now = noon.add(const Duration(minutes: 6));
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    expect(lookups, hasLength(2));
    // Past a tick, which draws the button again.
    await tester.pump(const Duration(seconds: 1));
    expectAlarmed();
    await answer(tester, SavedLevel(4860, LevelSource.usgs, now));
    await expectCalm(tester);
  });

  Future<void> resume(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
  }

  for (final (name, away) in [('in view', false), ('while away', true)]) {
    testWidgets('holds through a later lookup after a level ends $name', (
      tester,
    ) async {
      await show(tester);
      await answer(tester, gauge);
      if (away) {
        tester.binding
          ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
          ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      }
      now = noon.add(const Duration(days: 8));
      if (!away) {
        await tester.pump(const Duration(seconds: 1));
        expectAlarmed();
      }
      await resume(tester);
      expect(lookups, hasLength(2));
      for (var tick = 0; tick < 3; tick++) {
        await tester.pump(const Duration(seconds: 1));
        expectAlarmed();
      }
    });
  }

  group('without a level, the panel', () {
    final field = find.byType(TextField);

    Future<void> slide(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> comeBack(WidgetTester tester) async {
      now = now.add(const Duration(minutes: 6));
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
    }

    testWidgets('opens by itself once the lookup has failed, and takes no '
        'focus', (tester) async {
      await show(tester);
      await slide(tester);
      expect(field, findsNothing);

      await answer(tester, null);
      await slide(tester);
      expect(field.hitTestable(), findsOneWidget);
      expectAlarmed();
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isFalse,
      );
      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('slides out', (tester) async {
      await show(tester);
      await answer(tester, null);
      final bar = tester.getRect(find.byType(AppBar)).bottom;
      final panel = find.byType(SingleChildScrollView);
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.getRect(panel).top, lessThan(bar));
      await slide(tester);
      expect(tester.getRect(panel).top, bar);
    });

    for (final (name, features) in const [
      ('Android', FakeAccessibilityFeatures(disableAnimations: true)),
      ('an iPhone', FakeAccessibilityFeatures(reduceMotion: true)),
    ]) {
      testWidgets('is there at once where $name leaves out motion', (
        tester,
      ) async {
        await show(tester, features: features);
        lookups.last.complete(null);
        await tester.pump();
        await tester.pump();
        expect(
          tester.getRect(find.byType(SingleChildScrollView)).top,
          tester.getRect(find.byType(AppBar)).bottom,
        );
      });
    }

    testWidgets('stays closed when a level comes in time', (tester) async {
      await show(tester);
      await answer(tester, gauge);
      await slide(tester);
      expect(field, findsNothing);
    });

    testWidgets('stays closed with a level from before', (tester) async {
      for (final (saved, savedGauge) in [(typed, null), (null, gauge)]) {
        await show(tester, saved: saved, gauge: savedGauge);
        await answer(tester, null);
        await slide(tester);
        expect(field, findsNothing);
      }
    });

    testWidgets('opens once, however long there is no level', (tester) async {
      await show(tester);
      await answer(tester, null);
      await slide(tester);
      await tester.tap(anchor);
      await slide(tester);
      expect(field, findsNothing);
      expectAlarmed();

      await comeBack(tester);
      await slide(tester);
      expect(field, findsNothing);
      expectAlarmed();
      await answer(tester, null);
      await slide(tester);
      expect(field, findsNothing);
      expectAlarmed();

      // Nor when a level has come and gone.
      await comeBack(tester);
      await answer(tester, SavedLevel(4860, LevelSource.usgs, now));
      now = now.add(const Duration(days: 8));
      await slide(tester);
      await slide(tester);
      expectAlarmed();
      expect(field, findsNothing);
    });

    testWidgets('counts as opened when the user was first', (tester) async {
      await show(tester);
      await tester.tap(anchor);
      await slide(tester);
      await answer(tester, null);
      await slide(tester);
      expect(field, findsOneWidget);
      await tester.tap(anchor);
      await slide(tester);
      await slide(tester);
      expect(field, findsNothing);
    });

    testWidgets('waits for the menu and its pages to close', (tester) async {
      await show(tester);
      await tester.tap(find.byTooltip('Open navigation menu'));
      await slide(tester);
      await answer(tester, null);
      await slide(tester);
      expect(field, findsNothing);
      expect(find.byType(Drawer), findsOneWidget);

      await tester.tap(find.widgetWithText(ListTile, strings.helpTitle));
      await slide(tester);
      await slide(tester);
      expect(find.byType(HelpPage), findsOneWidget);
      expect(find.byType(TextField, skipOffstage: false), findsNothing);

      await tester.pageBack();
      await slide(tester);
      await slide(tester);
      await slide(tester);
      expect(find.byType(HelpPage), findsNothing);
      expect(field, findsOneWidget);
    });

    testWidgets('stays when a level comes later', (tester) async {
      await show(tester);
      await answer(tester, null);
      await slide(tester);
      await comeBack(tester);
      await answer(tester, SavedLevel(4860, LevelSource.usgs, now));
      await slide(tester);
      expect(find.text('4860.0'), findsOneWidget);
      await expectCalm(tester);
    });

    for (final (name, agreed) in [
      ('not agreed to', null),
      ('agreed to in older words', Agreement('2020-01-01', termsSha256, noon)),
    ]) {
      testWidgets('is not over terms $name', (tester) async {
        // Kept from the test before, the terms would never come.
        rootBundle.clear();
        addTearDown(rootBundle.clear);
        SharedPreferencesAsyncPlatform.instance =
            InMemorySharedPreferencesAsync.empty();
        var started = 0;
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            home: TermsGate(
              agreement: agreed,
              start: () {
                started++;
                return DepthScreen(
                  keepScreenOn: ValueNotifier(false),
                  lake: lake,
                  lakes: const [],
                  onOpenLake: (_) {},
                  location: const Stream.empty(),
                  compass: const Stream.empty(),
                  savedLevel: null,
                  onLevelChanged: (_) {},
                  savedGaugeLevel: null,
                  fetchGaugeLevel: () async => null,
                  onGaugeLevelChanged: (_) {},
                  now: () => now,
                );
              },
            ),
          ),
        );
        for (var i = 0; i < 5; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await slide(tester);
        }
        expect(started, 0);
        expect(find.byType(TextField, skipOffstage: false), findsNothing);
        await tester.tap(find.text(strings.agree));
        await slide(tester);
        await slide(tester);
        expect(started, 1);
        expect(field, findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      });
    }
  });
}
