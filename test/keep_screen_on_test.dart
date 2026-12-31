import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/keep_screen_on.dart';
import 'package:lakes/settings_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  late List<bool> wakelock;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    wakelock = [];
  });

  ValueNotifier<bool> setting(bool saved) => keepScreenOnSetting(
    saved,
    wakelock: ({required enable}) async => wakelock.add(enable),
  );

  test('is off at first, and leaves the screen alone', () async {
    expect(await loadKeepScreenOn(), isFalse);
    expect(setting(false).value, isFalse);
    expect(wakelock, isEmpty);
  });

  test('keeps the screen on from the start when it was saved', () async {
    await saveKeepScreenOn(true);

    expect(setting(await loadKeepScreenOn()).value, isTrue);
    expect(wakelock, [true]);
  });

  test('is off when the saved value cannot be read', () async {
    await SharedPreferencesAsync().setString('keep_screen_on', 'yes');

    expect(await loadKeepScreenOn(), isFalse);
  });

  testWidgets('the switch acts at once, and only on is stored', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: SettingsPage(keepScreenOn: setting(false))),
    );
    final preferences = SharedPreferencesAsync();
    bool shown() => tester.widget<Switch>(find.byType(Switch)).value;
    expect(find.text('Uses more battery.'), findsOneWidget);
    expect(shown(), isFalse);

    await tester.tap(find.text('Keep the screen on'));
    await tester.pumpAndSettle();
    expect(shown(), isTrue);
    expect(wakelock, [true]);
    expect(await preferences.getBool('keep_screen_on'), isTrue);

    await tester.tap(find.text('Keep the screen on'));
    await tester.pumpAndSettle();
    expect(shown(), isFalse);
    expect(wakelock, [true, false]);
    expect(await preferences.getKeys(), isEmpty);
  });

  testWidgets('the page fits a narrow phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 53 / 17;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(home: SettingsPage(keepScreenOn: setting(false))),
    );

    expect(tester.takeException(), isNull);
  });
}
