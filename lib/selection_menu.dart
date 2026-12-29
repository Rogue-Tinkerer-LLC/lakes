import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// The menu over selected text on a page.
Widget pageMenu(BuildContext context, SelectableRegionState region) =>
    _menu(context, region.contextMenuAnchors, region.contextMenuButtonItems);

/// The menu over selected text in a field. A newer iPhone draws its own, which
/// can paste without asking first.
Widget fieldMenu(BuildContext context, EditableTextState field) =>
    SystemContextMenu.isSupportedByField(field)
    ? SystemContextMenu.editableText(editableTextState: field)
    : _menu(context, field.contextMenuAnchors, field.contextMenuButtonItems);

/// Flutter's own buttons for these menus do not take the font of the theme.
Widget _menu(
  BuildContext context,
  TextSelectionToolbarAnchors anchors,
  List<ContextMenuButtonItem> items,
) {
  final apple = Theme.of(context).platform == TargetPlatform.iOS;
  final style = apple
      ? const TextStyle(
          fontFamily: fontFamily,
          fontSize: 15,
          letterSpacing: -0.15,
        )
      : const TextStyle(fontFamily: fontFamily);
  return AdaptiveTextSelectionToolbar(
    anchors: anchors,
    children: [
      for (final (i, item) in items.indexed)
        if (AdaptiveTextSelectionToolbar.getButtonLabel(context, item)
            case final label when label.isNotEmpty)
          TextSelectionToolbarTextButton(
            padding: apple
                ? const EdgeInsets.symmetric(horizontal: 16, vertical: 18)
                : TextSelectionToolbarTextButton.getPadding(i, items.length),
            onPressed: item.onPressed,
            alignment: AlignmentDirectional.centerStart,
            child: Text(label, style: style),
          )
        else
          // Has an icon and no words.
          ...AdaptiveTextSelectionToolbar.getAdaptiveButtons(context, [item]),
    ],
  );
}
