import 'package:material_ui/material_ui.dart';

import 'link_tile.dart';
import 'selection_menu.dart';
import 'strings.dart' as strings;

const termsAsset = 'assets/legal/terms.md';
const privacyAsset = 'assets/legal/privacy.md';

/// A legal document bundled with the app, so it reads with no signal.
class LegalPage extends StatelessWidget {
  const LegalPage({super.key, required this.title, required this.asset});

  final String title;
  final String asset;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(child: LegalText(asset: asset)),
  );
}

/// The scrolling text of a bundled document.
class LegalText extends StatefulWidget {
  const LegalText({super.key, required this.asset, this.header, this.onLoaded});

  final String asset;

  /// Scrolls with the text, above it.
  final Widget? header;

  /// Called once the text is here to show. Never called if it fails to load.
  final VoidCallback? onLoaded;

  @override
  State<LegalText> createState() => _LegalTextState();
}

class _LegalTextState extends State<LegalText> {
  late final Future<List<LegalBlock>> _blocks = DefaultAssetBundle.of(context)
      .loadString(widget.asset)
      .then((markdown) {
        final blocks = parseLegal(markdown);
        if (mounted) widget.onLoaded?.call();
        return blocks;
      });

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _blocks,
    builder: (context, snapshot) {
      final blocks =
          snapshot.data ??
          [if (snapshot.hasError) const LegalParagraph(strings.pageNotLoaded)];
      final header = widget.header;
      final above = header == null ? 0 : 1;
      return SelectionArea(
        contextMenuBuilder: pageMenu,
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          itemCount: above + blocks.length,
          itemBuilder: (context, i) =>
              i < above ? header! : _Block(blocks[i - above]),
        ),
      );
    },
  );
}

sealed class LegalBlock {
  const LegalBlock();
}

class LegalHeading extends LegalBlock {
  const LegalHeading(this.level, this.text);

  final int level;
  final String text;
}

class LegalParagraph extends LegalBlock {
  const LegalParagraph(this.text);

  final String text;
}

class LegalBullet extends LegalBlock {
  const LegalBullet(this.depth, this.text);

  final int depth;
  final String text;
}

class LegalLink extends LegalBlock {
  const LegalLink(this.url);

  final String url;
}

/// One row of a table, with the table's column headings.
class LegalRow extends LegalBlock {
  const LegalRow(this.headings, this.cells);

  final List<String> headings;
  final List<String> cells;
}

/// Reads the little Markdown the bundled documents use, where every paragraph,
/// bullet, and table row is one line.
List<LegalBlock> parseLegal(String markdown) {
  final blocks = <LegalBlock>[];
  List<String>? headings;
  for (final line in markdown.split('\n')) {
    final text = line.trim();
    if (text.startsWith('|')) {
      final cells = [
        for (final cell in text.substring(1, text.length - 1).split('|'))
          cell.trim(),
      ];
      if (headings == null) {
        headings = cells;
      } else if (cells.first != '---') {
        blocks.add(LegalRow(headings, cells));
      }
      continue;
    }
    headings = null;
    if (text.isEmpty) continue;
    final mark = text.split(' ').first;
    final rest = text.substring(mark.length).trim();
    blocks.add(switch (mark) {
      '#' || '##' || '###' => LegalHeading(mark.length, rest),
      '-' => LegalBullet((line.length - line.trimLeft().length) ~/ 2, rest),
      '>' => LegalParagraph(rest),
      _ when text.startsWith('https://') => LegalLink(text),
      _ => LegalParagraph(text),
    });
  }
  return blocks;
}

class _Block extends StatelessWidget {
  const _Block(this.block);

  final LegalBlock block;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return switch (block) {
      LegalHeading(:final level, :final text) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Semantics(
          header: true,
          child: Text(
            text,
            style: switch (level) {
              1 => theme.headlineSmall,
              2 => theme.titleLarge,
              _ => theme.titleMedium,
            }?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
      ),
      LegalParagraph(:final text) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: _Rich(text),
      ),
      LegalBullet(:final depth, :final text) => Padding(
        padding: EdgeInsets.only(left: 16.0 * depth, bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('•  ', style: theme.bodyLarge),
            Expanded(child: _Rich(text)),
          ],
        ),
      ),
      LegalLink(:final url) => LinkTile(title: strings.issuesLabel, url: url),
      // Three columns are too narrow to read on a phone, so each row stacks.
      LegalRow(:final headings, :final cells) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Divider(),
            for (final (i, cell) in cells.indexed)
              Padding(
                padding: EdgeInsets.only(left: i == 0 ? 0 : 16, bottom: 4),
                child: _Rich('${headings[i]}: $cell'),
              ),
          ],
        ),
      ),
    };
  }
}

/// Text whose `**marked**` parts are bold.
class _Rich extends StatelessWidget {
  const _Rich(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        for (final (i, part) in text.split('**').indexed)
          TextSpan(
            text: part,
            style: i.isOdd
                ? const TextStyle(fontWeight: FontWeight.bold)
                : null,
          ),
      ],
    ),
    style: Theme.of(context).textTheme.bodyLarge,
  );
}
