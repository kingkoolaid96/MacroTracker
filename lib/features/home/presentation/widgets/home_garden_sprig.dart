import 'package:flutter/material.dart';
import 'package:macro_tracker/core/theme/app_theme.dart';

/// A small, non-interactive botanical accent for the home title.
class HomeGardenSprig extends StatelessWidget {
  const HomeGardenSprig({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      key: const Key('home-garden-sprig'),
      width: 30,
      height: 26,
      child: CustomPaint(painter: _SprigPainter(SolarPalette.of(context))),
    ),
  );
}

class _SprigPainter extends CustomPainter {
  final SolarPalette palette;
  _SprigPainter(this.palette);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 30, size.height / 26);
    final stem = Paint()
      ..color = palette.green.withValues(alpha: .85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      Path()
        ..moveTo(5, 23)
        ..quadraticBezierTo(16, 20, 20, 6),
      stem,
    );
    final leftLeaf = Path()
      ..moveTo(14, 17)
      ..quadraticBezierTo(4, 17, 6, 9)
      ..quadraticBezierTo(13, 9, 14, 17)
      ..close();
    final rightLeaf = Path()
      ..moveTo(17, 12)
      ..quadraticBezierTo(18, 3, 27, 3)
      ..quadraticBezierTo(26, 11, 17, 12)
      ..close();
    canvas.drawPath(
      leftLeaf,
      Paint()..color = palette.green.withValues(alpha: .68),
    );
    canvas.drawPath(
      rightLeaf,
      Paint()..color = palette.lime.withValues(alpha: .85),
    );
    canvas.drawCircle(
      const Offset(25, 18),
      1.4,
      Paint()..color = palette.gold.withValues(alpha: .9),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SprigPainter oldDelegate) =>
      palette.green != oldDelegate.palette.green ||
      palette.lime != oldDelegate.palette.lime ||
      palette.gold != oldDelegate.palette.gold;
}
