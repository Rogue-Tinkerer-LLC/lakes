import 'package:material_ui/material_ui.dart';

import 'strings.dart' as strings;

/// Opens and closes the panel with the depth and the water level.
class PanelButton extends StatelessWidget {
  const PanelButton({super.key, required this.open, required this.onPressed});

  final bool open;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      expanded: open,
      child: IconButton(
        icon: const Icon(Icons.anchor),
        tooltip: strings.openPanel,
        onPressed: onPressed,
      ),
    ),
  );
}
