import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../engine/pose.dart';
import '../models/character.dart';
import 'ink.dart';

/// Something held in one hand, drawn before the fingers close around it.
void paintHandProp(
    Canvas canvas, Prop prop, Offset hand, double side, Look look, double time) {
  canvas.save();
  canvas.translate(hand.dx, hand.dy);
  final ink = look.line;
  switch (prop) {
    case Prop.mug:
      final cup = Path()
        ..addRRect(RRect.fromRectAndCorners(
            Rect.fromCenter(center: Offset(-side * 14, -8), width: 38, height: 42),
            bottomLeft: const Radius.circular(12),
            bottomRight: const Radius.circular(12),
            topLeft: const Radius.circular(4),
            topRight: const Radius.circular(4)));
      canvas.drawArc(Rect.fromCenter(center: Offset(side * 6, -8), width: 22, height: 24), 0,
          math.pi * 2, false, pen(ink, 9));
      inked(canvas, cup, const Color(0xFFF7EBDD), ink);
      canvas.drawLine(Offset(-side * 14 - 17, -4), Offset(-side * 14 + 17, -4),
          pen(look.accent, 6));
      paintSteam(canvas, Offset(-side * 14, -34), time, 0.6);
    case Prop.phone:
      canvas.rotate(-side * 0.18);
      final body = Path()
        ..addRRect(RRect.fromRectAndRadius(
            Rect.fromCenter(center: const Offset(0, -16), width: 36, height: 66),
            const Radius.circular(7)));
      inked(canvas, body, const Color(0xFF3B3547), ink);
      canvas.drawCircle(const Offset(-9, -40), 4, Paint()..color = const Color(0xFF8A84A0));
      canvas.drawCircle(const Offset(0, -10), 6, Paint()..color = look.eyeLight);
    case Prop.spoon:
      canvas.drawLine(const Offset(0, -30), const Offset(-7, 58), pen(ink, 11));
      canvas.drawLine(const Offset(0, -30), const Offset(-7, 58), pen(const Color(0xFFC98C55), 6.5));
      canvas.drawOval(Rect.fromCenter(center: const Offset(-8, 62), width: 22, height: 30),
          Paint()..color = const Color(0xFFC98C55));
    case Prop.knife:
      final blade = Path()
        ..moveTo(-6, 4)
        ..lineTo(-74, 6)
        ..quadraticBezierTo(-70, 28, -44, 30)
        ..lineTo(-6, 26)
        ..close();
      inked(canvas, blade, const Color(0xFFDDE6EC), ink, 4);
    case Prop.pencil:
      canvas.drawLine(const Offset(8, -26), const Offset(-8, 22), pen(ink, 9));
      canvas.drawLine(const Offset(8, -26), const Offset(-6, 16), pen(const Color(0xFFF2B63C), 5.5));
      canvas.drawLine(const Offset(8, -26), const Offset(7, -23), pen(const Color(0xFFEE7F87), 6));
    case Prop.wateringCan:
      final can = Path()
        ..moveTo(-34, 6)
        ..lineTo(22, 6)
        ..lineTo(26, 56)
        ..lineTo(-38, 56)
        ..close();
      final spout = Path()
        ..moveTo(-34, 44)
        ..lineTo(-88, 6)
        ..lineTo(-96, 14)
        ..lineTo(-36, 58)
        ..close();
      inked(canvas, spout, const Color(0xFF5AA68C), ink);
      inked(canvas, can, const Color(0xFF6CBFA0), ink);
      canvas.drawArc(const Rect.fromLTWH(-30, -14, 48, 40), math.pi, math.pi, false, pen(ink, 6));
      final water = pen(const Color(0xCC9ADCF5), 3);
      for (var i = 0; i < 4; i++) {
        final fall = (time * 1.6 + i * 0.25) % 1;
        canvas.drawLine(Offset(-92 - i * 4 - fall * 10, 14 + fall * 90),
            Offset(-93 - i * 4 - fall * 11, 24 + fall * 90), water);
      }
    case Prop.lantern:
      final flicker = 1 + math.sin(time * 9) * 0.05 + math.sin(time * 23) * 0.03;
      final glow = Rect.fromCircle(center: const Offset(0, 50), radius: 130 * flicker);
      canvas.drawCircle(
          glow.center,
          130 * flicker,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = const RadialGradient(
                    colors: [Color(0x99FFA24D), Color(0x33FF7A2D), Color(0x00FF7A2D)])
                .createShader(glow));
      canvas.drawArc(const Rect.fromLTWH(-15, -4, 30, 36), math.pi, math.pi, false, pen(ink, 5));
      final glass = Path()
        ..addRRect(RRect.fromRectAndRadius(
            const Rect.fromLTWH(-19, 22, 38, 52), const Radius.circular(9)));
      inked(canvas, glass, const Color(0xFFFFE2A0), ink);
      canvas.drawPath(
          Path()
            ..moveTo(0, 32)
            ..quadraticBezierTo(14 * flicker, 54, 0, 66)
            ..quadraticBezierTo(-14 * flicker, 54, 0, 32),
          Paint()..color = const Color(0xFFFF7A2D));
      for (final y in const [22.0, 74.0]) {
        canvas.drawLine(Offset(-21, y), Offset(21, y), pen(ink, 10));
        canvas.drawLine(Offset(-21, y), Offset(21, y), pen(look.accent, 6));
      }
    case Prop.book || Prop.controller || Prop.sketchpad || Prop.none:
      break;
  }
  canvas.restore();
}

/// Something held between both hands.
void paintHeld(Canvas canvas, Prop prop, Offset centre, Look look, double time) {
  canvas.save();
  canvas.translate(centre.dx, centre.dy);
  final ink = look.line;
  switch (prop) {
    case Prop.book:
      for (final side in const [-1.0, 1.0]) {
        final cover = Path()
          ..moveTo(0, -34)
          ..lineTo(side * 62, -46)
          ..lineTo(side * 58, 34)
          ..lineTo(0, 44)
          ..close();
        inked(canvas, cover, side < 0 ? look.eye : darker(look.eye, 0.2), ink);
      }
      canvas.drawLine(const Offset(0, -34), const Offset(0, 44), pen(ink, 4));
      canvas.drawLine(const Offset(-46, -18), const Offset(-18, -13), pen(look.eyeLight, 4));
      canvas.drawLine(const Offset(-44, -4), const Offset(-24, -1), pen(look.eyeLight, 3));
    case Prop.controller:
      final pad = Path()
        ..moveTo(-40, -16)
        ..quadraticBezierTo(0, -26, 40, -16)
        ..quadraticBezierTo(58, 22, 44, 30)
        ..quadraticBezierTo(30, 32, 20, 14)
        ..lineTo(-20, 14)
        ..quadraticBezierTo(-30, 32, -44, 30)
        ..quadraticBezierTo(-58, 22, -40, -16)
        ..close();
      inked(canvas, pad, const Color(0xFFF4F0F7), ink);
      canvas.drawCircle(const Offset(-16, 2), 6, Paint()..color = const Color(0xFF5E5870));
      canvas.drawCircle(const Offset(13, 3), 3.6, Paint()..color = const Color(0xFFFF6B6B));
      canvas.drawCircle(const Offset(21, -3), 3.6, Paint()..color = const Color(0xFF4FB3E8));
    case Prop.sketchpad:
      canvas.rotate(-0.07);
      final pad = Path()
        ..addRRect(RRect.fromRectAndRadius(
            const Rect.fromLTWH(-66, -48, 122, 88), const Radius.circular(5)));
      inked(canvas, pad, const Color(0xFFFFFAF0), ink);
      final line = pen(look.eye, 2.6);
      canvas.drawCircle(const Offset(-20, -12), 15, line);
      canvas.drawPath(
          Path()
            ..moveTo(-33, -19)
            ..lineTo(-30, -34)
            ..lineTo(-20, -26)
            ..lineTo(-10, -34)
            ..lineTo(-7, -19),
          line);
      canvas.drawLine(const Offset(12, -14), const Offset(42, -14), line);
    default:
      break;
  }
  canvas.restore();
}

/// Lazy curls of steam rising from [at].
void paintSteam(Canvas canvas, Offset at, double time, double size) {
  for (var i = 0; i < 3; i++) {
    final rise = (time * 0.35 + i / 3) % 1;
    final alpha = math.sin(rise * math.pi) * 0.5;
    final x = at.dx + (i - 1) * 13 * size;
    final y = at.dy - rise * 74 * size;
    final bend = math.sin(time * 1.6 + i * 2) * 10 * size;
    canvas.drawPath(
        Path()
          ..moveTo(x, y)
          ..cubicTo(x + bend, y - 12 * size, x - bend, y - 24 * size, x + bend * 0.4, y - 38 * size),
        pen(Colors.white.withValues(alpha: alpha), 6 * size));
  }
}
