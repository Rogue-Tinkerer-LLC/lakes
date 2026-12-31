import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lakes/agreement.dart';
import 'package:lakes/depth_screen.dart';
import 'package:lakes/keep_screen_on.dart';
import 'package:lakes/lake_home.dart';
import 'package:lakes/legal_page.dart';
import 'package:lakes/main.dart' as app;
import 'package:lakes/strings.dart' as strings;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'fixtures.dart';

/// Counts the clients the app makes, and gives it no network.
class _Offline extends HttpOverrides {
  int clients = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    clients++;
    throw const SocketException('offline');
  }
}

/// Loads every asset the way [result] says.
class _Bundle extends CachingAssetBundle {
  _Bundle(this.result);

  final Future<ByteData> result;

  @override
  Future<ByteData> load(String key) => result;
}

/// Reads the wakelock plugin's own message as the list of its fields.
class _WakelockCodec extends StandardMessageCodec {
  const _WakelockCodec();

  @override
  Object? readValueOfType(int type, ReadBuffer buffer) =>
      type == 129 ? readValue(buffer) : super.readValueOfType(type, buffer);
}

void main() {
  late List<String> channels;

  /// Each message to the wakelock, true to keep the screen on.
  late List<Object?> wakelock;
  late _Offline network;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    channels = [];
    wakelock = [];
    // A later test would wait forever on the copy an earlier one cached.
    addTearDown(rootBundle.clear);
    final before = HttpOverrides.current;
    HttpOverrides.global = network = _Offline();
    addTearDown(() => HttpOverrides.global = before);
  });

  final compass = RegExp('rotation_sensor|orientation');
  const battery = 'plus/charging';

  /// Runs the real app and records every platform channel it talks to.
  Future<void> launch(WidgetTester tester) async {
    addTearDown(LicenseRegistry.reset);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.allMessagesHandler = (channel, handler, message) {
      channels.add(channel);
      if (channel.contains('wakelock')) {
        final [[enable]] =
            const _WakelockCodec().decodeMessage(message)! as List;
        wakelock.add(enable);
      }
      const codec = StandardMethodCodec();
      return switch (channel) {
        // Location is switched off.
        _ when channel.contains('geolocator') => Future.value(
          codec.encodeSuccessEnvelope(false),
        ),
        _ when channel.contains(compass) => Future.value(
          codec.encodeSuccessEnvelope(null),
        ),
        _ when channel.contains(battery) => Future.value(
          codec.encodeSuccessEnvelope(null),
        ),
        _ when channel.contains('wakelock') => Future.value(
          const StandardMessageCodec().encodeMessage([null]),
        ),
        _ => handler?.call(message),
      };
    };
    addTearDown(() => messenger.allMessagesHandler = null);
    await tester.runAsync(app.main);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  /// Closes the app and lets its retry timer run out.
  Future<void> quit(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  final usesLocation = contains(contains('geolocator'));
  final readsCompass = contains(matches(compass));
  final keepsScreenOn = contains(contains('wakelock'));
  final readsBattery = contains(contains(battery));

  testWidgets('asks first, and starts nothing before that', (tester) async {
    await launch(tester);

    expect(find.byType(LegalText), findsOneWidget);
    expect(find.byType(LakeHome), findsNothing);
    expect(find.byTooltip('Open navigation menu'), findsNothing);
    expect(
      find.text(
        'You must agree to these terms to use the app. Please read sections 3 '
        'to 6. They say how wrong the depth can be, what is up to you, and '
        'what we are not liable for.',
      ),
      findsOneWidget,
    );
    expect(find.text('I agree').hitTestable(), findsOneWidget);
    expect(channels, isNot(usesLocation));
    expect(channels, isNot(readsCompass));
    expect(channels, isNot(keepsScreenOn));
    expect(channels, isNot(readsBattery));
    expect(network.clients, 0);

    await tester.tap(find.text('I agree'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await untilLakeOpens(tester);

    expect(find.byType(DepthScreen), findsOneWidget);
    expect(find.byType(LegalText), findsNothing);
    expect(channels, usesLocation);
    expect(channels, readsCompass);
    expect(channels, readsBattery);
    expect(channels, isNot(keepsScreenOn));
    // The USGS, then the state.
    expect(network.clients, 2);
    final json = await SharedPreferencesAsync().getString('terms_agreement');
    final saved = jsonDecode(json!) as Map<String, Object?>;
    expect(saved.keys, {'version', 'sha256', 'agreed_at'});
    expect(saved['version'], termsVersion);
    expect(saved['sha256'], termsSha256);
    expect(saved['agreed_at'], endsWith('Z'));
    expect(
      DateTime.now().difference(DateTime.parse(saved['agreed_at'] as String)),
      lessThan(const Duration(minutes: 1)),
    );
    await quit(tester);
  });

  testWidgets('keeps the screen on when set to, once agreed', (tester) async {
    await saveKeepScreenOn(true);
    await launch(tester);
    expect(channels, isNot(keepsScreenOn));

    await tester.tap(find.text('I agree'));
    await tester.pump();
    await untilLakeOpens(tester);
    expect(wakelock, [true]);
    await quit(tester);
  });

  testWidgets('keeps the screen on while charging, once agreed', (
    tester,
  ) async {
    await launch(tester);
    await tester.tap(find.text('I agree'));
    await tester.pump();
    await untilLakeOpens(tester);
    expect(channels, isNot(keepsScreenOn));

    unawaited(
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'dev.fluttercommunity.plus/charging',
        const StandardMethodCodec().encodeSuccessEnvelope('charging'),
        null,
      ),
    );
    await tester.pump();
    expect(wakelock, [true]);
    await quit(tester);
  });

  testWidgets('opens the privacy policy before anyone agrees', (tester) async {
    await launch(tester);

    await tester.tap(find.widgetWithText(ListTile, 'Privacy policy'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<LegalPage>(find.byType(LegalPage)).asset,
      privacyAsset,
    );
    expect(
      find.text('Lake Pueblo Depth Map: Privacy Policy').hitTestable(),
      findsOneWidget,
    );
    expect(channels, isNot(usesLocation));
    expect(network.clients, 0);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(LakeHome), findsNothing);
    expect(find.text('I agree').hitTestable(), findsOneWidget);
    expect(await loadAgreement(), isNull);
  });

  testWidgets('goes straight to the depth once agreed', (tester) async {
    await saveAgreement(Agreement(termsVersion, termsSha256, noon));
    await launch(tester);
    await untilLakeOpens(tester);

    expect(find.byType(DepthScreen), findsOneWidget);
    expect((await loadAgreement())!.agreedAt, noon);
    // The USGS, then the state.
    expect(network.clients, 2);
    await quit(tester);
  });

  for (final (name, stored) in [
    (
      'the terms have a new date',
      '{"version":"2026-01-01","sha256":"$termsSha256",'
          '"agreed_at":"2026-01-02T03:04:05.000Z"}',
    ),
    (
      'the terms have a new hash under the same date',
      '{"version":"$termsVersion","sha256":"0000",'
          '"agreed_at":"2026-01-02T03:04:05.000Z"}',
    ),
    // As builds 1 to 4 stored it.
    (
      'the stored agreement has no hash',
      '{"version":"$termsVersion","agreed_at":"2026-01-02T03:04:05.000Z"}',
    ),
  ]) {
    testWidgets('asks again when $name', (tester) async {
      await SharedPreferencesAsync().setString('terms_agreement', stored);
      await launch(tester);

      expect(find.byType(LakeHome), findsNothing);
      expect(
        find.text(
          'The terms have changed. You must agree to the new ones to use the '
          'app. Please read sections 3 to 6. They say how wrong the depth can '
          'be, what is up to you, and what we are not liable for.',
        ),
        findsOneWidget,
      );
      expect(channels, isNot(usesLocation));
      expect(network.clients, 0);
    });
  }

  for (final (name, stored) in <(String, Object)>[
    ('a missing field', '{"version":"$termsVersion"}'),
    (
      'a hash that is not text',
      '{"version":"$termsVersion","sha256":1,'
          '"agreed_at":"2026-01-02T03:04:05.000Z"}',
    ),
    ('a value that is not text', true),
    ('text that is not JSON', 'x{'),
  ]) {
    testWidgets('asks again when the stored agreement has $name', (
      tester,
    ) async {
      final preferences = SharedPreferencesAsync();
      stored is bool
          ? await preferences.setBool('terms_agreement', stored)
          : await preferences.setString('terms_agreement', stored as String);
      await launch(tester);

      expect(find.byType(LegalText), findsOneWidget);
      expect(find.text('I agree').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('fits a narrow phone with large text', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await launch(tester);

    expect(tester.takeException(), isNull);
    expect(find.text('I agree').hitTestable(), findsOneWidget);
  });

  for (final (message, earlier) in [
    ('first run', null),
    ('changed terms', Agreement('2026-01-01', termsSha256, noon)),
  ]) {
    for (final size in const [
      Size(320, 568),
      Size(568, 320),
      Size(375, 667),
      Size(667, 375),
    ]) {
      testWidgets('leaves room for the terms: $message, $size', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        // The largest text an iPhone offers.
        tester.platformDispatcher.textScaleFactorTestValue = 53 / 17;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          MaterialApp(
            home: TermsGate(
              agreement: earlier,
              start: () => const Placeholder(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byType(LegalText)).height, greaterThan(100));
        final policy = find.widgetWithText(ListTile, 'Privacy policy');
        await tester.scrollUntilVisible(
          policy,
          100,
          scrollable: find
              .descendant(
                of: find.byType(LegalText),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        expect(tester.getSize(policy).height, greaterThanOrEqualTo(48));
        // The title, from the file itself, so that new wording needs no new
        // test.
        final title = File(termsAsset).readAsLinesSync().first.substring(2);
        await tester.scrollUntilVisible(
          find.text(title),
          100,
          scrollable: find
              .descendant(
                of: find.byType(LegalText),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pump();
        // Overlap, not a tap: large text can make it taller than the view.
        final view = tester.getRect(find.byType(LegalText));
        expect(tester.getRect(find.text(title)).overlaps(view), isTrue);
        await tester.tap(find.text('I agree'));
        await tester.pump();
        expect(find.byType(Placeholder), findsOneWidget);
      });
    }
  }

  /// Shows the gate with terms that load as [terms] says.
  Future<void> gate(WidgetTester tester, Future<ByteData> terms) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DefaultAssetBundle(
          bundle: _Bundle(terms),
          child: TermsGate(agreement: null, start: () => const Placeholder()),
        ),
      ),
    );
    await tester.pump();
  }

  bool enabled(WidgetTester tester) =>
      tester.widget<FilledButton>(find.byType(FilledButton)).enabled;

  Future<void> expectNoAgreement(WidgetTester tester) async {
    expect(enabled(tester), isFalse);
    await tester.tap(find.text('I agree'));
    await tester.pump();
    expect(find.byType(Placeholder), findsNothing);
    expect(await loadAgreement(), isNull);
  }

  testWidgets('cannot agree to terms that did not load', (tester) async {
    final load = Completer<ByteData>();
    await gate(tester, load.future);
    load.completeError(FlutterError('Unable to load asset'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text(strings.pageNotLoaded), findsOneWidget);
    await expectNoAgreement(tester);
  });

  testWidgets('cannot agree to terms that are still loading', (tester) async {
    await gate(tester, Completer<ByteData>().future);
    await tester.pump(const Duration(minutes: 1));

    expect(find.text(strings.pageNotLoaded), findsNothing);
    await expectNoAgreement(tester);
  });

  testWidgets('can agree once the terms have loaded', (tester) async {
    final load = Completer<ByteData>();
    await gate(tester, load.future);
    expect(enabled(tester), isFalse);

    load.complete(ByteData.sublistView(File(termsAsset).readAsBytesSync()));
    await tester.pumpAndSettle();
    expect(enabled(tester), isTrue);
    expect(find.text(strings.pageNotLoaded), findsNothing);
    await tester.tap(find.text('I agree'));
    await tester.pump();

    expect(find.byType(Placeholder), findsOneWidget);
    expect((await loadAgreement())!.version, termsVersion);
  });

  test('the sections that the notices name are the ones they mean', () {
    final lines = File(termsAsset).readAsLinesSync();

    expect(lines.where((line) => line.startsWith(RegExp('## [3-6]\\.'))), [
      '## 3. How wrong the depth can be',
      '## 4. Your responsibility as the operator',
      '## 5. No warranty',
      '## 6. Limit of liability',
    ]);
  });

  test('the terms show the date that identifies them', () {
    final lines = File(termsAsset).readAsLinesSync();

    expect(lines[2], termsVersion);
  });

  test('the hash is that of the bundled terms', () {
    expect(
      termsSha256,
      '${sha256.convert(File(termsAsset).readAsBytesSync())}',
      reason:
          'The terms changed. A new hash asks everyone to agree again, so '
          'update termsSha256 only once the new text is final, and the date '
          'too if they changed in substance.',
    );
  });

  test('a new privacy policy asks everyone to agree again', () {
    final policyDate = File(privacyAsset).readAsLinesSync()[2];

    expect(
      DateTime.parse(termsVersion).isBefore(DateTime.parse(policyDate)),
      isFalse,
      reason:
          'The privacy policy is dated $policyDate, after the terms of '
          '$termsVersion. The terms promise to ask again when it changes: move '
          'the date of the terms and termsVersion to $policyDate or later.',
    );
  });
}
