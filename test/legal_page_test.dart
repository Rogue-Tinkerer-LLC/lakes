import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonar/legal_page.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fake_launcher.dart';

void main() {
  const issues = 'https://github.com/Rogue-Tinkerer-LLC/pueblo/issues';

  group('parseLegal', () {
    test('reads headings, paragraphs, bullets, and links', () {
      final blocks = parseLegal(
        '# Title\n\nSome text.\n\n- One\n  - Two\n\n> Quoted\n\n$issues\n',
      );

      expect(blocks, [
        isA<LegalHeading>()
            .having((b) => b.level, 'level', 1)
            .having((b) => b.text, 'text', 'Title'),
        isA<LegalParagraph>().having((b) => b.text, 'text', 'Some text.'),
        isA<LegalBullet>()
            .having((b) => b.depth, 'depth', 0)
            .having((b) => b.text, 'text', 'One'),
        isA<LegalBullet>()
            .having((b) => b.depth, 'depth', 1)
            .having((b) => b.text, 'text', 'Two'),
        isA<LegalParagraph>().having((b) => b.text, 'text', 'Quoted'),
        isA<LegalLink>().having((b) => b.url, 'url', issues),
      ]);
    });

    test('keeps the headings of each table with its rows', () {
      final rows = parseLegal(
        '| A | B |\n| --- | --- |\n| 1 | 2 |\n\n| C |\n| --- |\n| 3 |\n',
      ).cast<LegalRow>();

      expect(rows.map((row) => row.headings), [
        ['A', 'B'],
        ['C'],
      ]);
      expect(rows.map((row) => row.cells), [
        ['1', '2'],
        ['3'],
      ]);
    });
  });

  for (final (title, asset) in [
    ('Terms of service', termsAsset),
    ('Privacy policy', privacyAsset),
  ]) {
    group(title, () {
      final text = File(asset).readAsStringSync();

      test('has sections and whole tables', () {
        final blocks = parseLegal(text);

        expect(blocks.whereType<LegalHeading>().length, greaterThan(3));
        for (final row in blocks.whereType<LegalRow>()) {
          expect(row.cells, hasLength(row.headings.length));
        }
      });

      test('gives the issues page as its only address', () {
        expect(
          RegExp(r'https?://\S+').allMatches(text).map((m) => m.group(0)),
          [issues],
        );
        expect(text, isNot(contains('@')));
        expect(text, isNot(contains('PLACEHOLDER')));
      });

      testWidgets('reads to the end and links to the issues page', (
        tester,
      ) async {
        final launcher = FakeLauncher();
        UrlLauncherPlatform.instance = launcher;
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          MaterialApp(
            home: LegalPage(title: title, asset: asset),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text(issues),
          700,
          scrollable: find.byType(Scrollable).first,
          maxScrolls: 200,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(issues));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(launcher.launched, [issues]);
      });
    });
  }
}
