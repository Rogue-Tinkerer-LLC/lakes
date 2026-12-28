import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:sonar/phone_height.dart';

void main() {
  group('storage', () {
    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
    });

    test('starts at 3 ft', () async {
      expect(await loadPhoneHeight(), 3);
    });

    test('keeps a height between runs', () async {
      await savePhoneHeight(7.5);

      expect(await loadPhoneHeight(), 7.5);
    });
  });

  group('PhoneHeightField', () {
    late List<double> changes;

    Future<void> type(WidgetTester tester, String text) async {
      changes = [];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PhoneHeightField(feet: 3, onChanged: changes.add),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
    }

    const message = 'Enter a height from 0 to 30 ft. Still using 3.0 ft.';

    testWidgets('explains a low entry reads too deep', (tester) async {
      await type(tester, '3');
      await tester.tap(find.byTooltip('Explain Phone height above water (ft)'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Only used for a level from GPS. If this number is too low, the '
          'depth reads too deep. It does not change a level you already set '
          'from GPS.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('takes both ends of the range', (tester) async {
      await type(tester, '0');
      expect(changes, [0]);
      expect(find.text(message), findsNothing);

      await type(tester, '30');
      expect(changes, [30]);
      expect(find.text(message), findsNothing);
    });

    testWidgets('turns down anything else', (tester) async {
      for (final text in ['-1', '30.1', 'tall', '']) {
        await type(tester, text);

        expect(changes, isEmpty);
        expect(find.text(message), findsOneWidget);
      }
    });

    testWidgets('names the last good entry as the one in use', (tester) async {
      await type(tester, '7');
      await tester.enterText(find.byType(TextField), '99');
      await tester.pump();

      expect(changes, [7]);
      expect(
        find.text('Enter a height from 0 to 30 ft. Still using 7.0 ft.'),
        findsOneWidget,
      );
    });
  });
}
