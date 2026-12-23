import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../engine/pose.dart';
import '../models/character.dart';
import 'ink.dart';

/// Head, hair and face. Local origin is mid-face, the chin sits near y = 74
/// and the crown near y = -92.
class HeadPainter {
  HeadPainter(this.look);

  final Look look;
  static const double _scale = 1.14;

  void _enter(Canvas canvas, Offset at, double angle) {
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(angle)
      ..scale(_scale);
  }

  // ---------------------------------------------------------------- back hair
  void paintBack(Canvas canvas, Offset at, double angle, Pose p, double time) {
    _enter(canvas, at, angle * 0.6);
    canvas.translate(-p.headTurn * 6, 0);
    final w = math.sin(time * 1.2) * 4 - p.walk * p.facing * 10;
    final dark = look.hairShade;
    switch (look.hairStyle) {
      case HairStyle.long:
        final back = Path()
          ..moveTo(-66, -30)
          ..cubicTo(-96, 40, -84, 110, -92 + w, 186)
          ..quadraticBezierTo(-62 + w, 178, -48 + w, 204)
          ..quadraticBezierTo(-22 + w, 184, 0 + w, 202)
          ..quadraticBezierTo(24 + w, 184, 50 + w, 204)
          ..quadraticBezierTo(62 + w, 178, 92 + w, 186)
          ..cubicTo(84, 110, 96, 40, 66, -30)
          ..close();
        inked(canvas, back, dark, look.line, 4.4);
      case HairStyle.tousled:
        inked(
            canvas,
            Path()
              ..moveTo(-62, -20)
              ..quadraticBezierTo(-72, 26, -58, 52)
              ..lineTo(-40, 40)
              ..lineTo(40, 40)
              ..lineTo(58, 52)
              ..quadraticBezierTo(72, 26, 62, -20)
              ..close(),
            dark,
            look.line,
            4.4);
      case HairStyle.bob:
        inked(
            canvas,
            Path()
              ..moveTo(-66, -30)
              ..cubicTo(-92, 20, -86, 62, -76 + w * 0.5, 90)
              ..quadraticBezierTo(-40, 104, 0, 92)
              ..quadraticBezierTo(40, 104, 76 + w * 0.5, 90)
              ..cubicTo(86, 62, 92, 20, 66, -30)
              ..close(),
            dark,
            look.line,
            4.4);
      case HairStyle.puffs:
        for (final side in const [-1.0, 1.0]) {
          final c = Offset(side * 72, -70 + math.sin(time * 2.2 + side) * 2 - p.hop * 0.5);
          final puff = Path();
          for (var i = 0; i < 9; i++) {
            puff.addOval(Rect.fromCircle(
                center: c + Offset.fromDirection(i * math.pi * 2 / 9, 23), radius: 17));
          }
          puff.addOval(Rect.fromCircle(center: c, radius: 27));
          canvas.drawPath(puff, pen(look.line, 4.6));
          canvas.drawPath(puff, Paint()..color = look.hair);
          for (var i = 0; i < 5; i++) {
            canvas.drawArc(
                Rect.fromCircle(
                    center: c + Offset.fromDirection(i * 1.3 + 0.4, 15), radius: 10),
                i * 1.1, 2.4, false, pen(look.hairShade, 3));
          }
        }
      case HairStyle.tied:
        final tail = Path()
          ..moveTo(-18, 30)
          ..cubicTo(-66 + w, 80, -58 + w * 2, 130, -92 + w * 3, 196)
          ..cubicTo(-50 + w * 2, 176, -26 + w, 130, 10, 60)
          ..close();
        inked(canvas, tail, look.hair, look.line, 4.4);
        inked(
            canvas,
            Path()
              ..moveTo(-64, -26)
              ..quadraticBezierTo(-76, 30, -56, 60)
              ..lineTo(56, 60)
              ..quadraticBezierTo(76, 30, 64, -26)
              ..close(),
            dark,
            look.line,
            4.4);
    }
    canvas.restore();
  }

  // -------------------------------------------------------------- face + hair
  void paintFront(
      Canvas canvas, Offset at, double angle, Pose p, Face f, double time) {
    _enter(canvas, at, angle);
    final t = p.headTurn;
    final nod = p.headNod * 5;

    for (final side in const [-1.0, 1.0]) {
      final ear = Path()
        ..addOval(Rect.fromCenter(center: Offset(side * 60 - t * 7, 14), width: 19, height: 29));
      inked(canvas, ear, look.skin, look.line, 4.2);
      canvas.drawArc(
          Rect.fromCenter(center: Offset(side * 60 - t * 7, 14), width: 8, height: 15),
          0, 5, false, pen(look.skinShade, 2));
    }

    // The jaw drops with the mouth, which is most of what sells speech.
    final jaw = f.mouthOpen * 4.5;
    final chinX = t * 9;
    final wide = look.broad ? 41.0 : 36.0;
    final chin = look.broad ? 11.0 : 6.0;
    final faceShape = Path()
      ..moveTo(-60, -30)
      ..cubicTo(-62, 14, -58, 34, -wide + chinX * 0.6, 54 + jaw * 0.6)
      ..quadraticBezierTo(-20 + chinX, 71 + jaw, -chin + chinX, 75 + jaw)
      ..quadraticBezierTo(chinX, 77 + jaw, chin + chinX, 75 + jaw)
      ..quadraticBezierTo(20 + chinX, 71 + jaw, wide + chinX * 0.6, 54 + jaw * 0.6)
      ..cubicTo(58, 34, 62, 14, 60, -30)
      ..cubicTo(54, -92, -54, -92, -60, -30)
      ..close();
    inked(canvas, faceShape, look.skin, look.line, 4.4);

    canvas.save();
    canvas.clipPath(faceShape);
    // Shadow under the fringe and down the far cheek.
    final soft = Paint()..color = look.skinShade.withValues(alpha: 0.55);
    canvas.drawPath(
        Path()
          ..moveTo(-70, -90)
          ..lineTo(-70, -8 + nod)
          ..quadraticBezierTo(0, -30 + nod, 70, -8 + nod)
          ..lineTo(70, -90)
          ..close(),
        soft);
    canvas.drawPath(
        Path()
          ..moveTo(70, -20)
          ..lineTo(50, -10)
          ..quadraticBezierTo(55, 32, 22, 82)
          ..lineTo(80, 90)
          ..close(),
        soft);
    canvas.translate(t * 13, nod);
    _blush(canvas, f);
    canvas.restore();

    canvas.save();
    canvas.translate(t * 13, nod);
    for (final side in const [-1.0, 1.0]) {
      final squeeze = 1 - 0.22 * math.max(0.0, t * side);
      canvas.save();
      canvas.translate(side * 27.5, 7);
      canvas.scale(side * squeeze, 1);
      _eye(canvas, f, side);
      canvas.restore();
    }
    canvas.drawLine(Offset(t * 3 - 1.5, 33), Offset(t * 3 + 2, 34.5),
        pen(darker(look.skinShade, 0.25), 2.4));
    _mouth(canvas, f, Offset(t * 2, 50));
    if (f.tears > 0.05) _tears(canvas, f, time);
    if (look.glasses) _glasses(canvas);
    canvas.restore();

    _fringe(canvas, p, time);
    _brows(canvas, p, f);
    canvas.restore();
  }

  void _blush(Canvas canvas, Face f) {
    if (f.blush < 0.05) return;
    for (final side in const [-1.0, 1.0]) {
      final c = Offset(side * 39, 32);
      final area = Rect.fromCenter(center: c, width: 34, height: 19);
      canvas.drawOval(
        area,
        Paint()
          ..shader = RadialGradient(colors: [
            const Color(0xFFFF6F7D).withValues(alpha: 0.55 * f.blush),
            const Color(0x00FF6F7D),
          ]).createShader(area),
      );
      final dash = pen(const Color(0xFFE2566B).withValues(alpha: 0.5 * f.blush), 1.6);
      for (var i = -1; i <= 1; i++) {
        canvas.drawLine(c + Offset(i * 6.0 + 2, -3), c + Offset(i * 6.0 - 1, 3), dash);
      }
    }
  }

  /// Brows show through the fringe, so every mood reads.
  void _brows(Canvas canvas, Pose p, Face f) {
    canvas.save();
    canvas.translate(p.headTurn * 13, p.headNod * 5);
    for (final side in const [-1.0, 1.0]) {
      canvas.save();
      canvas.translate(side * 27.5, 7);
      canvas.scale(side * (1 - 0.22 * math.max(0.0, p.headTurn * side)), 1);
      final brow = Path()
        ..moveTo(-13, -26 - f.browRaise * 6 - f.browTilt * 6)
        ..quadraticBezierTo(2, -32 - f.browRaise * 7, 18,
            -25 - f.browRaise * 5 + f.browTilt * 6);
      canvas.drawPath(
          brow, pen(darker(look.hairShade, 0.35), look.broad ? 4.4 : 3));
      canvas.restore();
    }
    canvas.restore();
  }

  /// Drawn for the right-hand eye; the left is mirrored.
  void _eye(Canvas canvas, Face f, double side) {
    final ink = darker(look.line, 0.25);
    final open = (f.lids * (1 - f.blink)).clamp(0.0, 1.25).toDouble();

    if (f.joy > 0.5) {
      canvas.drawPath(
          Path()
            ..moveTo(-15, 5)
            ..quadraticBezierTo(1, -14, 17, 4),
          pen(ink, 4.4));
      return;
    }
    if (open < 0.16) {
      canvas.drawPath(
          Path()
            ..moveTo(-15, 5)
            ..quadraticBezierTo(2, 14, 18, 4),
          pen(ink, 4.2));
      canvas.drawLine(const Offset(15, 6), const Offset(22, 9), pen(ink, 2.6));
      return;
    }

    final tall = look.broad ? 15.0 : 18.5;
    final upper = -tall * open;
    final lower = look.broad ? 11.0 : 14.0;
    final white = Path()
      ..moveTo(-15, 5)
      ..quadraticBezierTo(-12, upper, 3, upper - 1)
      ..quadraticBezierTo(16, upper + 2, 18, 1)
      ..quadraticBezierTo(13, lower + 2, 1, lower)
      ..quadraticBezierTo(-11, lower, -15, 5)
      ..close();
    canvas.drawPath(white, Paint()..color = const Color(0xFFFFFDFB));
    canvas.save();
    canvas.clipPath(white);

    final centre = Offset(1 + f.lookX * side * 5, -1 + f.lookY * 5);
    final iris = Rect.fromCenter(center: centre, width: 24, height: look.broad ? 26 : 30);
    canvas.drawOval(
        iris,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [darker(look.eye, 0.45), look.eye, look.eyeLight],
            stops: const [0, 0.45, 1],
          ).createShader(iris));
    canvas.drawOval(iris.deflate(0.8), pen(darker(look.eye, 0.55), 2));
    canvas.drawOval(Rect.fromCenter(center: centre + const Offset(0, -1), width: 9, height: 13),
        Paint()..color = darker(look.eye, 0.75));
    // Light caught in the lower iris.
    canvas.drawArc(iris.deflate(4.5), 0.5, 2.1, false,
        pen(lighter(look.eyeLight, 0.35).withValues(alpha: 0.9), 2.6));
    // The lid's shadow over the eye.
    canvas.drawRect(Rect.fromLTRB(-20, upper - 4, 24, upper + 6),
        Paint()..color = const Color(0x40301840));
    canvas.restore();
    // Highlights stay on the same side of both eyes.
    canvas.drawOval(
        Rect.fromCenter(center: centre + Offset(-4.5 * side, -7), width: 8, height: 9),
        Paint()..color = Colors.white);
    canvas.drawCircle(centre + Offset(5 * side, 6), 2.3, Paint()..color = Colors.white);

    // Lashes.
    final lash = Path()
      ..moveTo(-16, 5)
      ..quadraticBezierTo(-13, upper - 1, 3, upper - 2)
      ..quadraticBezierTo(17, upper + 1, 21, 1)
      ..quadraticBezierTo(15, upper + 6, 3, upper + 3)
      ..quadraticBezierTo(-10, upper + 4, -16, 5)
      ..close();
    canvas.drawPath(lash, Paint()..color = ink);
    canvas.drawPath(lash, pen(ink, 1.6));
    if (!look.broad) {
      canvas.drawLine(Offset(16, upper + 8), Offset(24, upper + 3), pen(ink, 2.8));
      canvas.drawLine(const Offset(18, 0), const Offset(25, -3), pen(ink, 2.6));
    }
    canvas.drawPath(
        Path()
          ..moveTo(-6, lower + 1)
          ..quadraticBezierTo(5, lower + 3, 14, lower - 4),
        pen(ink.withValues(alpha: 0.75), 1.9));
    canvas.drawPath(
        Path()
          ..moveTo(-9, upper - 5)
          ..quadraticBezierTo(3, upper - 9, 14, upper - 4),
        pen(darker(look.skinShade, 0.25), 1.7));
  }

  void _mouth(Canvas canvas, Face f, Offset at) {
    final ink = darker(look.line, 0.15);
    canvas.save();
    canvas.translate(at.dx, at.dy);
    final half =
        (12.5 + f.mouthWidth * 5.5 - f.mouthRound * 4 + math.max(0, f.smile) * 3).clamp(5.0, 24.0);
    final curl = f.smile * 5.5;
    final open = f.mouthOpen;
    if (open < 0.07) {
      canvas.drawPath(
          Path()
            ..moveTo(-half, -curl * 0.6)
            ..quadraticBezierTo(0, curl * 1.1 + 1, half, -curl * 0.6),
          pen(ink, 2.8));
      canvas.drawLine(const Offset(-4, 9), const Offset(4, 9),
          pen(look.skinShade.withValues(alpha: 0.8), 2));
      canvas.restore();
      return;
    }
    final drop = 4 + open * 20;
    final corner = -curl * 0.55;
    final roof = -2.5 - f.mouthRound * 4 - open * 1.5;
    final shape = Path()
      ..moveTo(-half, corner)
      ..quadraticBezierTo(-half * 0.45, roof, 0, roof + 1)
      ..quadraticBezierTo(half * 0.45, roof, half, corner)
      ..cubicTo(half * 0.92, drop * 0.8, half * 0.45, drop, 0, drop)
      ..cubicTo(-half * 0.45, drop, -half * 0.92, drop * 0.8, -half, corner)
      ..close();
    canvas.drawPath(shape, Paint()..color = const Color(0xFF7A1F33));
    canvas.save();
    canvas.clipPath(shape);
    if (open > 0.22) {
      canvas.drawOval(
          Rect.fromCenter(center: Offset(0, drop + 1), width: half * 1.45, height: drop * 0.85),
          Paint()..color = const Color(0xFFF0808A));
    }
    if (f.mouthRound < 0.6) {
      final teeth = Path()
        ..moveTo(-half, roof - 3)
        ..lineTo(half, roof - 3)
        ..lineTo(half, corner + 1)
        ..quadraticBezierTo(0, roof + 5 + open * 3, -half, corner + 1)
        ..close();
      canvas.drawPath(teeth, Paint()..color = const Color(0xFFFFFCF6));
    }
    canvas.restore();
    canvas.drawPath(shape, pen(ink, 2.5));
    canvas.restore();
  }

  void _tears(Canvas canvas, Face f, double time) {
    for (final side in const [-1.0, 1.0]) {
      final fall = (time * 0.7 + (side > 0 ? 0.4 : 0)) % 1.0;
      final at = Offset(side * 32, 22 + fall * 34);
      final alpha = f.tears * (1 - fall * 0.7);
      final drop = Path()
        ..moveTo(at.dx, at.dy - 8)
        ..quadraticBezierTo(at.dx + 6, at.dy + 3, at.dx, at.dy + 6)
        ..quadraticBezierTo(at.dx - 6, at.dy + 3, at.dx, at.dy - 8);
      canvas.drawPath(drop, Paint()..color = const Color(0xFF9AD8FF).withValues(alpha: alpha));
      canvas.drawPath(drop, pen(const Color(0xFF4F9BD0).withValues(alpha: alpha), 1.4));
    }
  }

  void _glasses(Canvas canvas) {
    final frame = pen(const Color(0xFF3A2A2E), 3);
    for (final side in const [-1.0, 1.0]) {
      final lens = Rect.fromCenter(center: Offset(side * 28.5, 9), width: 47, height: 43);
      final r = RRect.fromRectAndRadius(lens, const Radius.circular(20));
      canvas.drawRRect(r, Paint()..color = const Color(0x1FFFFFFF));
      canvas.drawLine(lens.centerLeft + const Offset(9, 9), lens.center + const Offset(-6, -13),
          pen(const Color(0x55FFFFFF), 4));
      canvas.drawRRect(r, frame);
    }
    canvas.drawPath(
        Path()
          ..moveTo(-5.5, 7)
          ..quadraticBezierTo(0, 3, 5.5, 7),
        frame);
  }

  // --------------------------------------------------------------- front hair
  void _fringe(Canvas canvas, Pose p, double time) {
    final t = p.headTurn;
    final w = math.sin(time * 1.2 + 0.5) * 2.2 - p.walk * p.facing * 4;
    canvas.save();
    canvas.translate(t * 6, 0);

    void lock(List<double> q, {Color? color}) {
      // root a, control, tip, control, root b
      final path = Path()
        ..moveTo(q[0], q[1])
        ..quadraticBezierTo(q[2], q[3], q[4] + w * 1.6, q[5])
        ..quadraticBezierTo(q[6], q[7], q[8], q[9])
        ..close();
      inked(canvas, path, color ?? look.hair, look.line, 4.2);
    }

    // Side locks go under the cap so their roots stay hidden.
    switch (look.hairStyle) {
      case HairStyle.long:
        lock(const [-68, -34, -84, 60, -64, 150, -48, 70, -50, -10]);
        lock(const [68, -34, 84, 60, 64, 150, 48, 70, 50, -10], color: look.hairShade);
      case HairStyle.bob:
        lock(const [-68, -30, -88, 40, -64, 96, -46, 56, -50, -4]);
        lock(const [68, -30, 88, 40, 64, 96, 46, 56, 50, -4], color: look.hairShade);
      case HairStyle.puffs:
        lock(const [-62, -18, -70, 22, -58, 44, -56, 16, -52, -20]);
        lock(const [62, -18, 70, 22, 58, 44, 56, 16, 52, -20], color: look.hairShade);
      case HairStyle.tied:
        lock(const [-66, -28, -82, 40, -62, 92, -52, 40, -50, -12]);
        lock(const [66, -28, 80, 34, 62, 82, 52, 34, 50, -12], color: look.hairShade);
      case HairStyle.tousled:
        break;
    }

    // Each list runs from the right temple to the left: tip, valley, tip...
    final (List<Offset> tips, double crown) = switch (look.hairStyle) {
      HairStyle.long => (
          const [
            Offset(66, 34), Offset(48, -20), Offset(38, 4), Offset(28, -26),
            Offset(6, 12), Offset(-8, -28), Offset(-24, 2), Offset(-40, -26),
            Offset(-54, 6), Offset(-54, -8), Offset(-66, 34),
          ],
          -98.0
        ),
      HairStyle.tousled => (
          const [
            Offset(65, 16), Offset(52, -30), Offset(42, -8), Offset(24, -36),
            Offset(14, -4), Offset(-4, -36), Offset(-20, 0), Offset(-34, -34),
            Offset(-48, -6), Offset(-54, -26), Offset(-66, 18),
          ],
          -96.0
        ),
      HairStyle.bob => (
          const [
            Offset(70, 40), Offset(50, -14), Offset(40, -8), Offset(30, -15),
            Offset(18, -7), Offset(8, -15), Offset(-4, -7), Offset(-14, -15),
            Offset(-26, -7), Offset(-38, -15), Offset(-70, 40),
          ],
          -98.0
        ),
      HairStyle.puffs => (
          const [
            Offset(62, 2), Offset(50, -36), Offset(30, -30), Offset(16, -48),
            Offset(-6, -20), Offset(-20, -46), Offset(-36, -16), Offset(-46, -38),
            Offset(-52, -26), Offset(-54, -36), Offset(-62, 2),
          ],
          -92.0
        ),
      HairStyle.tied => (
          const [
            Offset(66, 44), Offset(50, -26), Offset(38, -10), Offset(26, -46),
            Offset(18, -30), Offset(8, -52), Offset(-16, 16), Offset(-24, -22),
            Offset(-44, 14), Offset(-50, -18), Offset(-68, 50),
          ],
          -100.0
        ),
    };

    final cap = Path()
      ..moveTo(tips.last.dx + w * 0.4, tips.last.dy)
      ..cubicTo(-80, -40, -58, crown - 4, 0, crown - 4)
      ..cubicTo(58, crown - 4, 80, -40, tips.first.dx + w * 0.4, tips.first.dy);
    for (var i = 1; i < tips.length; i++) {
      final from = tips[i - 1];
      final to = tips[i] + Offset(i.isEven ? w : 0, 0);
      final towardTip = i.isEven;
      final bend = towardTip
          ? Offset(from.dx * 0.45 + to.dx * 0.55 + 4, (from.dy + to.dy) / 2 + 7)
          : Offset(from.dx * 0.6 + to.dx * 0.4 + 1, (from.dy + to.dy) / 2 - 2);
      cap.quadraticBezierTo(bend.dx, bend.dy, to.dx, to.dy);
    }
    cap.close();
    inked(canvas, cap, look.hair, look.line, 4.6);

    canvas.save();
    canvas.clipPath(cap);
    canvas.drawPath(
        Path()
          ..moveTo(80, -100)
          ..quadraticBezierTo(44, -60, 56, 40)
          ..lineTo(90, 50)
          ..close(),
        Paint()..color = look.hairShade);
    // A broken band of light around the crown.
    final band = Path()
      ..moveTo(-60, -44)
      ..quadraticBezierTo(0, -74, 60, -44)
      ..lineTo(56, -34)
      ..lineTo(44, -49)
      ..lineTo(36, -38)
      ..lineTo(22, -55)
      ..lineTo(8, -41)
      ..lineTo(-6, -57)
      ..lineTo(-20, -41)
      ..lineTo(-32, -51)
      ..lineTo(-44, -36)
      ..lineTo(-52, -42)
      ..close();
    canvas.drawPath(band.shift(Offset(-t * 8, 0)),
        Paint()..color = look.hairShine.withValues(alpha: 0.75));
    final strand = pen(look.hairShade.withValues(alpha: 0.7), 2);
    for (var i = 1; i < tips.length - 1; i += 2) {
      final v = tips[i];
      canvas.drawPath(
          Path()
            ..moveTo(v.dx, v.dy)
            ..quadraticBezierTo(v.dx * 0.92, v.dy - 24, v.dx * 0.55, crown + 16),
          strand);
    }
    canvas.restore();

    switch (look.hairStyle) {
      case HairStyle.long:
        canvas.drawPath(
            Path()
              ..moveTo(-3, crown)
              ..quadraticBezierTo(8, crown - 22, 24, crown - 13),
            pen(look.line, 5));
        canvas.drawPath(
            Path()
              ..moveTo(-3, crown)
              ..quadraticBezierTo(8, crown - 22, 24, crown - 13),
            pen(look.hair, 2.4));
      case HairStyle.tousled:
        lock(const [-30, -84, -58, -110, -76, -92, -66, -82, -56, -62]);
        lock(const [-4, -92, -14, -122, -36, -122, -26, -104, -28, -84]);
        lock(const [26, -86, 26, -118, 8, -126, 6, -108, -6, -92]);
        lock(const [54, -62, 74, -92, 58, -110, 46, -98, 26, -86], color: look.hairShade);
        // Cooking bandana.
        final cloth = Path()
          ..moveTo(-69, -28)
          ..quadraticBezierTo(0, -78, 69, -28)
          ..lineTo(67, -46)
          ..quadraticBezierTo(0, -98, -67, -46)
          ..close();
        inked(canvas, cloth, const Color(0xFFE9A93A), look.line, 4.2);
        for (var i = -2; i <= 2; i++) {
          canvas.drawCircle(Offset(i * 24, -72 + i * i * 6.4), 3.2,
              Paint()..color = const Color(0xFFFFF1CF));
        }
      case HairStyle.bob:
        // Star clip.
        final star = Path();
        for (var i = 0; i < 10; i++) {
          final q = const Offset(-47, -26) +
              Offset.fromDirection(-math.pi / 2 + i * math.pi / 5, i.isEven ? 11 : 5);
          i == 0 ? star.moveTo(q.dx, q.dy) : star.lineTo(q.dx, q.dy);
        }
        star.close();
        inked(canvas, star, const Color(0xFFFFD25E), look.line, 3.4);
      case HairStyle.puffs:
        for (final side in const [-1.0, 1.0]) {
          final tie = Rect.fromCenter(center: Offset(side * 50, -62), width: 22, height: 14);
          canvas.save();
          canvas.translate(tie.center.dx, tie.center.dy);
          canvas.rotate(side * 0.9);
          final ring = Path()
            ..addRRect(RRect.fromRectAndRadius(
                Rect.fromCenter(center: Offset.zero, width: 13, height: 28),
                const Radius.circular(6)));
          inked(canvas, ring, look.top, look.line, 3.6);
          canvas.restore();
        }
      case HairStyle.tied:
        break;
    }
    canvas.restore();
  }
}
