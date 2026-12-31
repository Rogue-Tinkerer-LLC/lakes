import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/keep_screen_on.dart';
import 'package:lakes/settings_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const pluggedIn = {
  BatteryState.charging,
  BatteryState.full,
  BatteryState.connectedNotCharging,
};

void main() {
  late List<bool> wakelock;
  late StreamController<BatteryState> battery;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    wakelock = [];
    battery = StreamController(sync: true);
  });

  /// As the app starts it, from what is stored.
  Future<KeepScreenOn> start() async {
    final settings = KeepScreenOn(
      always: await loadKeepScreenOn(),
      whileCharging: await loadKeepScreenOnCharging(),
      battery: battery.stream,
      wakelock: ({required enable}) async => wakelock.add(enable),
    );
    addTearDown(settings.dispose);
    return settings;
  }

  group('screenStaysOn', () {
    for (final state in [...BatteryState.values, null]) {
      final plugged = pluggedIn.contains(state);
      test('is right for $state', () {
        bool on({required bool always, required bool whileCharging}) =>
            screenStaysOn(
              always: always,
              whileCharging: whileCharging,
              battery: state,
            );

        expect(on(always: false, whileCharging: false), isFalse);
        expect(on(always: false, whileCharging: true), plugged);
        expect(on(always: true, whileCharging: false), isTrue);
        expect(on(always: true, whileCharging: true), isTrue);
      });
    }
  });

  group('at first', () {
    test('is off, but on while charging', () async {
      expect(await loadKeepScreenOn(), isFalse);
      expect(await loadKeepScreenOnCharging(), isTrue);
    });

    test('leaves the screen alone when not plugged in', () async {
      await start();
      battery.add(BatteryState.discharging);

      expect(wakelock, isEmpty);
    });
  });

  test('follows the plug while the app runs', () async {
    await start();
    battery.add(BatteryState.charging);
    expect(wakelock, [true]);

    battery.add(BatteryState.full);
    expect(wakelock, [true]);

    battery.add(BatteryState.discharging);
    expect(wakelock, [true, false]);
  });

  test('lets the screen turn off once the battery cannot be read', () async {
    await start();
    battery.add(BatteryState.charging);
    battery.addError(StateError('unavailable'));
    expect(wakelock, [true, false]);

    battery.add(BatteryState.charging);
    expect(wakelock, [true, false, true]);
  });

  for (final failing in [true, false]) {
    test('tries again after the wakelock fails to be $failing', () async {
      var broken = true;
      final settings = KeepScreenOn(
        always: false,
        whileCharging: true,
        battery: battery.stream,
        wakelock: ({required enable}) async {
          wakelock.add(enable);
          if (broken && enable == failing) {
            throw PlatformException(code: 'boom');
          }
        },
      );
      addTearDown(settings.dispose);
      final state = failing ? BatteryState.charging : BatteryState.discharging;
      if (!failing) battery.add(BatteryState.charging);
      battery.add(state);
      await pumpEventQueue();
      wakelock.clear();

      broken = false;
      battery.add(state);
      expect(wakelock, [failing]);

      // It worked, so there is nothing more to do.
      await pumpEventQueue();
      battery.add(state);
      expect(wakelock, [failing]);
    });
  }

  test('ignores the plug with the second setting off', () async {
    await saveKeepScreenOnCharging(false);
    await start();
    battery.add(BatteryState.charging);

    expect(wakelock, isEmpty);
  });

  test('stays on from the start with the first setting on', () async {
    await saveKeepScreenOn(true);
    await start();
    battery
      ..add(BatteryState.charging)
      ..add(BatteryState.discharging);

    expect(wakelock, [true]);
  });

  test('stops listening to the battery when disposed', () async {
    final settings = KeepScreenOn(
      always: false,
      whileCharging: true,
      battery: battery.stream,
      wakelock: ({required enable}) async => wakelock.add(enable),
    );
    expect(battery.hasListener, isTrue);

    settings.dispose();
    expect(battery.hasListener, isFalse);
  });

  test('has the defaults when the saved values cannot be read', () async {
    await SharedPreferencesAsync().setString('keep_screen_on', 'yes');
    await SharedPreferencesAsync().setString(
      'keep_screen_on_while_charging',
      'no',
    );

    expect(await loadKeepScreenOn(), isFalse);
    expect(await loadKeepScreenOnCharging(), isTrue);
  });

  group('the Settings page', () {
    bool shown(WidgetTester tester, String title) => tester
        .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, title))
        .value;

    Future<void> tap(WidgetTester tester, String title) async {
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }

    testWidgets('keeps the screen on at once, and stores only on', (
      tester,
    ) async {
      const title = 'Keep the screen on';
      await tester.pumpWidget(
        MaterialApp(home: SettingsPage(keepScreenOn: await start())),
      );
      expect(find.text('Uses more battery.'), findsOneWidget);
      expect(shown(tester, title), isFalse);

      await tap(tester, title);
      expect(shown(tester, title), isTrue);
      expect(wakelock, [true]);
      expect(await loadKeepScreenOn(), isTrue);

      await tap(tester, title);
      expect(shown(tester, title), isFalse);
      expect(wakelock, [true, false]);
      expect(await SharedPreferencesAsync().getKeys(), isEmpty);
    });

    testWidgets('acts at once while charging, and stores only off', (
      tester,
    ) async {
      const title = 'Keep the screen on while charging';
      await tester.pumpWidget(
        MaterialApp(home: SettingsPage(keepScreenOn: await start())),
      );
      battery.add(BatteryState.charging);
      expect(shown(tester, title), isTrue);

      await tap(tester, title);
      expect(shown(tester, title), isFalse);
      expect(wakelock, [true, false]);
      expect(await loadKeepScreenOnCharging(), isFalse);

      await tap(tester, title);
      expect(shown(tester, title), isTrue);
      expect(wakelock, [true, false, true]);
      expect(await SharedPreferencesAsync().getKeys(), isEmpty);
    });

    testWidgets('fits a narrow phone with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 53 / 17;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(home: SettingsPage(keepScreenOn: await start())),
      );

      expect(tester.takeException(), isNull);
    });
  });
}
