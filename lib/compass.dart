import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'format.dart';
import 'heading.dart';
import 'strings.dart' as strings;

/// The top of a compass dial that turns under a fixed mark, with the heading
/// in the middle. Without a [heading] the dial is blank.
class Compass extends StatefulWidget {
  const Compass({super.key, required this.heading});

  /// Degrees from magnetic north.
  final double? heading;

  @override
  State<Compass> createState() => _CompassState();
}

class _CompassState extends State<Compass> {
  /// The heading, plus or minus whole turns, so that the dial always goes the
  /// short way around.
  late double? _turn = widget.heading;

  /// Where the dial is on its way to [_turn].
  double _drawn = 0;

  @override
  void didUpdateWidget(Compass oldWidget) {
    super.didUpdateWidget(oldWidget);
    final heading = widget.heading;
    if (heading == oldWidget.heading) return;
    _turn = heading == null || _turn == null
        ? heading
        : _drawn + turnBetween(_drawn, heading);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // Grows with the text, up to the width of the rows above.
      final double scale = clampDouble(
        MediaQuery.textScalerOf(context).scale(_textSize) / _textSize,
        1,
        max(1, (constraints.maxWidth - 32) / (2 * CompassPainter.radius)),
      );
      final colors = Theme.of(context).colorScheme;
      final style = DefaultTextStyle.of(context).style
          .copyWith(color: colors.onSurface);
      CompassPainter painter(double? heading) => CompassPainter(
        heading: heading,
        scale: scale,
        ink: colors.onSurface,
        faint:
            Theme.of(context).inputDecorationTheme.hintStyle?.color ??
            colors.onSurface,
        style: style,
      );
      final heading = widget.heading;
      final turn = _turn;
      return SizedBox(
        width: double.infinity,
        height: _height * scale,
        child: Stack(
          alignment: Alignment.bottomCenter,
          fit: StackFit.expand,
          children: [
            if (turn == null)
              CustomPaint(painter: painter(null))
            else
              TweenAnimationBuilder(
                tween: Tween(end: turn),
                duration: const Duration(milliseconds: 250),
                builder: (context, degrees, _) {
                  _drawn = degrees;
                  return CustomPaint(painter: painter(degrees));
                },
              ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Text(
                heading == null ? strings.noHeading : formatHeading(heading),
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: (heading == null ? 18 : _textSize) * scale,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

const _textSize = 30.0;

/// The rim to the inner edge of the band that holds the scale.
const _band = 38.0;

/// Less than half of the dial, so that a large one fits.
const _height = CompassPainter.rimTop + 100;

class CompassPainter extends CustomPainter {
  const CompassPainter({
    required this.heading,
    required this.scale,
    required this.ink,
    required this.faint,
    required this.style,
  });

  static const radius = 140.0;

  /// The room above the rim, for the mark that the dial turns under.
  static const rimTop = 16.0;

  /// North's arrowhead, and how far its letter is from the rim.
  static const arrowLength = 15.0;
  static const northFromRim = 27.0;

  final double? heading;
  final double scale;
  final Color ink;
  final Color faint;
  final TextStyle style;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.translate(size.width / 2, 0);
    canvas.scale(scale);
    const center = Offset(0, rimTop + radius);

    canvas.drawCircle(
      center,
      radius - _band / 2,
      Paint()
        ..color = ink.withValues(alpha: 0.1)
        ..style = PaintingStyle.stroke
        ..strokeWidth = _band,
    );
    final line = Paint()
      ..color = faint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawCircle(center, radius, line);
    canvas.drawCircle(center, radius - _band, line);

    final heading = this.heading;
    if (heading == null) return;

    canvas.drawPath(
      Path()
        ..moveTo(0, rimTop - 1)
        ..lineTo(-8, 0)
        ..lineTo(8, 0)
        ..close(),
      Paint()..color = ink,
    );

    for (var degrees = 0; degrees < 360; degrees += 5) {
      final angle = (degrees - heading) * pi / 180;
      Offset at(double fromRim, [double across = 0]) =>
          center +
          Offset(sin(angle), -cos(angle)) * (radius - fromRim) +
          Offset(cos(angle), sin(angle)) * across;

      if (degrees == 0) {
        // North alone has an arrowhead, so that it is not told by color.
        final (tip, left, right) = (
          at(1),
          at(1 + arrowLength, -11),
          at(1 + arrowLength, 11),
        );
        canvas.drawPath(
          Path()..addPolygon([tip, left, right], true),
          Paint()..color = ink,
        );
        _write(canvas, 'N', at(northFromRim), 18, FontWeight.w700);
        continue;
      }
      final (length, width) = switch (degrees) {
        _ when degrees % 30 == 0 => (11.0, 2.0),
        _ when degrees % 10 == 0 => (8.0, 1.5),
        _ => (5.0, 1.0),
      };
      canvas.drawLine(
        at(0),
        at(length),
        Paint()
          ..color = degrees % 30 == 0 ? ink : faint
          ..strokeWidth = width,
      );
      if (degrees % 90 == 0) {
        _write(
          canvas,
          compassPoint(degrees.toDouble()),
          at(24),
          18,
          FontWeight.w500,
        );
      } else if (degrees % 30 == 0) {
        _write(canvas, '$degrees', at(22), 13, FontWeight.w400);
      }
    }
  }

  void _write(
    Canvas canvas,
    String text,
    Offset center,
    double size,
    FontWeight weight,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(fontSize: size, fontWeight: weight),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, center - painter.size.center(Offset.zero));
    painter.dispose();
  }

  @override
  bool shouldRepaint(CompassPainter old) =>
      old.heading != heading ||
      old.scale != scale ||
      old.ink != ink ||
      old.faint != faint ||
      old.style != style;
}
