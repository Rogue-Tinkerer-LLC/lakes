import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'drop_panel.dart';
import 'strings.dart' as strings;

/// Opens and closes the panel with the depth and the water level.
class PanelButton extends StatefulWidget {
  const PanelButton({
    super.key,
    required this.open,
    required this.alarmed,
    required this.onPressed,
  });

  final bool open;

  /// Whether the app cannot go on without the user. The icon then pulses to the
  /// error color and back. It gets a badge too, for whom the color says little.
  final bool alarmed;
  final VoidCallback onPressed;

  @override
  State<PanelButton> createState() => _PanelButtonState();
}

class _PanelButtonState extends State<PanelButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(PanelButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  void _update() {
    if (!widget.alarmed || isStill(context)) {
      // Halfway is the error color, for an alarm that does not move.
      _pulse.value = widget.alarmed ? 0.5 : 0;
    } else if (!_pulse.isAnimating) {
      _pulse
        ..value = 0
        ..repeat();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return MergeSemantics(
      child: Semantics(
        expanded: widget.open,
        child: IconButton(
          icon: Stack(
            clipBehavior: Clip.none,
            children: [
              AnimatedBuilder(
                animation: _pulse,
                builder: (context, _) => Icon(
                  Icons.anchor,
                  color: Color.lerp(
                    colors.onSurface,
                    colors.error,
                    (1 - cos(_pulse.value * 2 * pi)) / 2,
                  ),
                ),
              ),
              if (widget.alarmed)
                Positioned(
                  top: -6,
                  right: -8,
                  child: CircleAvatar(
                    radius: 8,
                    backgroundColor: colors.onSurface,
                    child: Icon(
                      Icons.priority_high,
                      size: 12,
                      color: colors.surface,
                    ),
                  ),
                ),
            ],
          ),
          tooltip: widget.alarmed ? strings.levelNeeded : strings.openPanel,
          onPressed: widget.onPressed,
        ),
      ),
    );
  }
}
