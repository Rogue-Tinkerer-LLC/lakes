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

    testWidgets('says a low entry reads too deep', (tester) async {
      await type(tester, '3');

      expect(
        find.text(
          'Entering less than the real height makes the depth read too deep. '
          'Changing this does not change a level already set from GPS.',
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
  });
}
