import 'package:material_ui/material_ui.dart';

/// A stretch of a line of time under one of two clashing times: from [from] to
/// [to], both between 0 and 1, with [length] of it written beside it.
class ClashBar extends StatelessWidget {
  const new({
    required this.from,
    required this.to,
    required this.length,
    required this.icon,
    required this.color,
    super.key,
  });

  final double from;
  final double to;
  final String length;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 8,
    children: [
      Expanded(
        child: SizedBox(
          height: 14,
          child: CustomPaint(
            painter: _Bar(
              from,
              to,
              color,
              Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
        ),
      ),
      SizedBox(
        width: 96,
        child: Row(
          spacing: 4,
          children: [
            Icon(icon, size: 16, color: color),
            Flexible(
              child: Text(length, style: TextStyle(color: color)),
            ),
          ],
        ),
      ),
    ],
  );
}

class _Bar extends CustomPainter {
  const new(this.from, this.to, this.color, this.line);

  final double from;
  final double to;
  final Color color;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.height / 2;
    canvas
      ..drawRect(
        Rect.fromLTWH(0, middle - 1, size.width, 2),
        Paint()..color = line,
      )
      ..drawRect(
        Rect.fromLTRB(
          from * size.width,
          middle - 4,
          to * size.width,
          middle + 4,
        ),
        Paint()..color = color,
      )
      // Where this time was set.
      ..drawRect(
        Rect.fromLTWH(from * (size.width - 3), 0, 3, size.height),
        Paint()..color = color,
      );
  }

  @override
  bool shouldRepaint(_Bar old) =>
      old.from != from || old.to != to || old.color != color;
}
