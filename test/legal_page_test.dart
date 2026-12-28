import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonar/legal_page.dart';
import 'package:sonar/strings.dart' as strings;
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fake_launcher.dart';

class _NoPrivacy extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) => key == privacyAsset
      ? Future.error(StateError('gone'))
      : rootBundle.load(key);
}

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

  testWidgets('a failed privacy page does not name the terms', (tester) async {
    await tester.pumpWidget(
      DefaultAssetBundle(
        bundle: _NoPrivacy(),
        child: const MaterialApp(
          home: LegalPage(title: strings.privacyTitle, asset: privacyAsset),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'This page could not be loaded. Close the app and open it again.',
        findRichText: true,
      ),
      findsOneWidget,
    );
    expect(find.textContaining('terms', findRichText: true), findsNothing);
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

      testWidgets('shows its bullets, tables, and bold text', (tester) async {
        // Tall enough that the list builds every line.
        tester.view.physicalSize = const Size(800, 100000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        // A later test would wait forever on the copy this one cached.
        addTearDown(rootBundle.clear);
        await tester.pumpWidget(
          MaterialApp(
            home: LegalPage(title: title, asset: asset),
          ),
        );
        await tester.pumpAndSettle();

        // Read from the file itself, so that new wording needs no new test.
        String plain(String marked) => marked.replaceAll('**', '');
        final lines = [for (final line in text.split('\n')) line.trim()];

        final bullets = lines.where((line) => line.startsWith('- '));
        expect(bullets, isNotEmpty);
        for (final bullet in bullets) {
          expect(find.text(plain(bullet.substring(2))), findsWidgets);
        }

        expect(find.textContaining('•'), findsNWidgets(bullets.length));
        double left(String marked) =>
            tester.getTopLeft(find.text(plain(marked)).first).dx;
        final paragraph = lines.firstWhere(
          (line) => line.startsWith(RegExp('[A-Za-z]')),
        );
        expect(left(bullets.first.substring(2)), greaterThan(left(paragraph)));

        String? parent;
        for (final line in text.split('\n')) {
          if (line.startsWith('- ')) {
            parent = line.substring(2).trim();
          } else if (line.trimLeft().startsWith('- ')) {
            final child = line.trim().substring(2);
            expect(left(child), greaterThan(left(parent!)), reason: child);
          }
        }

        List<String>? headings;
        for (final line in lines) {
          if (!line.startsWith('|')) {
            headings = null;
            continue;
          }
          final cells = [
            for (final cell in line.split('|').skip(1)) cell.trim(),
          ]..removeLast();
          if (headings == null) {
            headings = cells;
          } else if (cells.first != '---') {
            for (final (i, cell) in cells.indexed) {
              expect(find.text(plain('${headings[i]}: $cell')), findsWidgets);
            }
          }
        }

        final bold = <String>{};
        for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
          expect(rich.text.toPlainText(), isNot(contains('**')));
          rich.text.visitChildren((span) {
            if (span is TextSpan && span.style?.fontWeight == FontWeight.bold) {
              bold.add(span.text ?? '');
            }
            return true;
          });
        }
        final marked = RegExp(r'\*\*(.+?)\*\*')
            .allMatches(text)
            .map((match) => match.group(1)!)
            .toSet();
        expect(marked, isNotEmpty);
        expect(bold, containsAll(marked));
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
