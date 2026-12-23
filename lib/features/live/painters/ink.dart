import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Small drawing vocabulary shared by the scene: tinted ink outlines, flat
/// fills, and one hard-edged shadow, the way cel animation is painted.

Paint pen(Color color, double width) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

Offset turn(Offset v, double angle) {
  final c = math.cos(angle);
  final s = math.sin(angle);
  return Offset(v.dx * c - v.dy * s, v.dx * s + v.dy * c);
}

Color darker(Color c, double amount) => Color.lerp(c, const Color(0xFF1A1026), amount)!;
Color lighter(Color c, double amount) => Color.lerp(c, const Color(0xFFFFF6E8), amount)!;

/// A tapered, round-ended tube from [a] to [b].
Path limb(Offset a, Offset b, double ra, double rb) {
  final d = b - a;
  if (d.distance < 0.01) return Path()..addOval(Rect.fromCircle(center: a, radius: ra));
  final angle = d.direction;
  return Path()
    ..moveTo((a + Offset.fromDirection(angle + math.pi / 2, ra)).dx,
        (a + Offset.fromDirection(angle + math.pi / 2, ra)).dy)
    ..arcTo(Rect.fromCircle(center: a, radius: ra), angle + math.pi / 2, math.pi, false)
    ..arcTo(Rect.fromCircle(center: b, radius: rb), angle - math.pi / 2, math.pi, false)
    ..close();
}

void inked(Canvas canvas, Path path, Color fill, Color line, [double width = 5]) {
  canvas
    ..drawPath(path, pen(line, width))
    ..drawPath(path, Paint()..color = fill);
}

/// Paints [shadow] only where it falls on [on].
void shade(Canvas canvas, Path on, Path shadow, Color color) {
  canvas
    ..save()
    ..clipPath(on)
    ..drawPath(shadow, Paint()..color = color)
    ..restore();
}
