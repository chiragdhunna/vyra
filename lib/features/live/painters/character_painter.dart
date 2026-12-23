import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../engine/pose.dart';
import '../models/character.dart';
import 'head_painter.dart';
import 'ink.dart';
import 'prop_painter.dart';

/// Draws a whole character from a [Pose] and a [Face]. The canvas origin is
/// the floor between their feet; see [Pose] for the units.
class CharacterPainter {
  CharacterPainter(this.look) : _head = HeadPainter(look);

  final Look look;
  final HeadPainter _head;

  static const double _hipHeight = 350;
  static const double _torso = 205;
  static const double _seatDrop = 160;

  double get _shoulder => look.broad ? 72 : 58;
  double get _sleeve => switch (look.outfit) {
        Outfit.hoodie => 22,
        Outfit.jacket => 21,
        Outfit.cardigan => 18,
        _ => 19,
      };

  void paint(Canvas canvas, Pose p, Face face, double time) {
    final hip = Offset(p.sway, -_hipHeight + p.drop + p.sit * _seatDrop - p.hop);
    Offset body(double x, double y) => hip + turn(Offset(x, y), p.lean);

    final neck = body(0, -_torso - 10);
    final headAngle = p.lean * 0.5 + p.headTilt;
    final head = neck + turn(Offset(p.headTurn * 5, -86 + p.headNod * 7), headAngle);

    if (p.sit < 0.6) {
      canvas.drawOval(
        Rect.fromCenter(center: Offset(p.sway * 0.4, 6), width: 210, height: 30),
        Paint()..color = const Color(0x40000000),
      );
    }

    if (look.outfit == Outfit.cloak) _cape(canvas, p, body, time);
    _head.paintBack(canvas, head, headAngle, p, time);
    final seated = p.sit > 0.5;
    if (!seated) _legs(canvas, p, hip);
    _torsoShape(canvas, p, hip, time);
    if (seated) _legs(canvas, p, hip); // the lap comes toward us

    // Neck, with the shadow the jaw throws on it.
    final neckWidth = look.broad ? 19.0 : 15.0;
    final neckPath = Path()
      ..moveTo(neck.dx - neckWidth, neck.dy + 16)
      ..lineTo(head.dx - neckWidth + 2, head.dy + 50)
      ..lineTo(head.dx + neckWidth - 2, head.dy + 50)
      ..lineTo(neck.dx + neckWidth, neck.dy + 16)
      ..quadraticBezierTo(neck.dx, neck.dy + 32, neck.dx - neckWidth, neck.dy + 16)
      ..close();
    inked(canvas, neckPath, look.skinShade, look.line);
    _collar(canvas, p, hip);

    _head.paintFront(canvas, head, headAngle, p, face, time);

    final shoulderL = body(-_shoulder, -_torso + 16);
    final shoulderR = body(_shoulder, -_torso + 16);
    final lift = Offset(0, p.drop + p.sit * 40 - p.hop);
    final handL = _reach(shoulderL, p.handL + lift + Offset(p.sway, 0));
    final handR = _reach(shoulderR, p.handR + lift + Offset(p.sway, 0));

    if (p.held != Prop.none) {
      paintHeld(canvas, p.held, Offset.lerp(handL, handR, 0.5)!, look, time);
    }
    _arm(canvas, shoulderL, handL, -1, p.spreadL, p.propL, time);
    _arm(canvas, shoulderR, handR, 1, p.spreadR, p.propR, time);
  }

  static const double _upper = 108;
  static const double _fore = 106;

  Offset _reach(Offset shoulder, Offset hand) {
    final d = hand - shoulder;
    const longest = _upper + _fore - 2;
    return d.distance <= longest ? hand : shoulder + d / d.distance * longest;
  }

  /// Two-bone reach. [side] picks which way the middle joint bends.
  static Offset _joint(Offset a, Offset b, double l1, double l2, double side) {
    final d = b - a;
    final length = d.distance.clamp(20.0, l1 + l2 - 0.5);
    final cosine =
        ((l1 * l1 + length * length - l2 * l2) / (2 * l1 * length)).clamp(-1.0, 1.0);
    final base = math.atan2(d.dy, d.dx);
    return a + Offset.fromDirection(base + math.acos(cosine) * side, l1);
  }

  void _arm(Canvas canvas, Offset shoulder, Offset hand, double side,
      double spread, Prop prop, double time) {
    // A hand near the chest means the arm points at the camera, so its bones
    // look shorter. The elbow hangs low or outward, whichever is more natural,
    // and slides between the two rather than snapping.
    final bone = ((hand - shoulder).distance * 0.62).clamp(66.0, _upper);
    final e1 = _joint(shoulder, hand, bone, bone, 1);
    final e2 = _joint(shoulder, hand, bone, bone, -1);
    double ease(Offset e) => e.dy + e.dx * side * 0.35;
    final prefer = ((ease(e1) - ease(e2)) / 50 + 0.5).clamp(0.0, 1.0);
    final e = Offset.lerp(e2, e1, prefer)!;
    final along = hand - e;
    final wrist = e + along * 0.84;
    final r = _sleeve;

    if (prop != Prop.none) paintHandProp(canvas, prop, hand, side, look, time);
    _hand(canvas, wrist, along.direction, side, spread, prop != Prop.none);

    final shortSleeve = look.outfit == Outfit.apron;
    final cuffAt = shortSleeve ? e + along * 0.14 : wrist;
    if (shortSleeve) {
      final skinArm = limb(e, wrist, 14, 10.5);
      inked(canvas, skinArm, look.skin, look.line);
      shade(canvas, skinArm, limb(e + const Offset(8, 7), wrist + const Offset(7, 6), 14, 10),
          look.skinShade);
    }
    final sleeve = shortSleeve
        ? limb(shoulder, e + along * 0.02, r, r * 0.9)
        : Path.combine(PathOperation.union, limb(shoulder, e, r, r * 0.86),
            limb(e, cuffAt, r * 0.86, r * 0.7));
    final cloth = look.outfit == Outfit.cloak ? const Color(0xFF6E5444) : look.top;
    final clothShade =
        look.outfit == Outfit.cloak ? const Color(0xFF513A30) : look.topShade;
    inked(canvas, sleeve, cloth, look.line);
    canvas.save();
    canvas.clipPath(sleeve);
    final off = Offset(r * 0.62, r * 0.5);
    canvas.drawPath(limb(shoulder + off, e + off, r, r * 0.9), Paint()..color = clothShade);
    canvas.drawPath(limb(e + off, cuffAt + off, r * 0.9, r * 0.74), Paint()..color = clothShade);
    final fold = pen(look.line.withValues(alpha: 0.45), 2);
    canvas.drawLine(e + turn(const Offset(0, -9), along.direction),
        e + turn(const Offset(14, 3), along.direction), fold);
    canvas.restore();
    // Melt the shoulder seam into the body.
    canvas.drawCircle(shoulder + Offset(-side * 11, 6), r * 0.5,
        Paint()..color = cloth);
    final cuff = (Path()
          ..addRRect(RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset.zero, width: 13, height: r * 1.72),
              const Radius.circular(5))))
        .transform((Matrix4.translationValues(cuffAt.dx, cuffAt.dy, 0)
              ..rotateZ(along.direction))
            .storage);
    inked(
      canvas,
      cuff,
      switch (look.outfit) {
        Outfit.jacket => look.accent,
        Outfit.cloak => look.accent,
        _ => clothShade,
      },
      look.line,
    );
  }

  void _hand(Canvas canvas, Offset wrist, double angle, double side,
      double spread, bool gripping) {
    canvas.save();
    canvas.translate(wrist.dx, wrist.dy);
    canvas.rotate(angle);
    canvas.scale(1, side); // thumbs toward the body
    final shape = Path()
      ..addPath(limb(const Offset(-3, 0), const Offset(13, 0), 9, 10.5), Offset.zero);
    if (gripping) {
      shape.addPath(limb(const Offset(14, -6), const Offset(17, 7), 7, 6), Offset.zero);
    } else {
      for (var i = 0; i < 4; i++) {
        final fan = (i - 1.5) * (0.07 + 0.17 * spread);
        final length = (i == 0 || i == 3 ? 12.0 : 15.5) + spread * 3;
        final root = Offset(16, (i - 1.5) * 5.1);
        shape.addPath(
            limb(root, root + Offset.fromDirection(fan, length), 3.9, 3.2), Offset.zero);
      }
    }
    final thumb = 0.5 + spread * 0.6;
    shape.addPath(
        limb(const Offset(4, 7), const Offset(4, 7) + Offset.fromDirection(thumb, 14), 4.6, 3.6),
        Offset.zero);
    canvas.scale(1.12);
    canvas.drawPath(shape, pen(look.line, 4.6));
    canvas.drawPath(shape, Paint()..color = look.skin);
    if (!gripping && spread < 0.4) {
      final crease = pen(look.skinShade, 1.4);
      for (final y in const [-2.6, 2.6]) {
        canvas.drawLine(Offset(18, y), Offset(29, y * 1.3), crease);
      }
    }
    canvas.restore();
  }

  void _legs(Canvas canvas, Pose p, Offset hip) {
    final r = look.broad ? 31.0 : 28.0;
    void leg(double side) {
      final Offset top = hip + Offset(side * 24, 2);
      Offset foot;
      Offset knee;
      if (p.sit > 0.5) {
        // Seated facing us: thighs come forward, shins drop to the floor.
        knee = hip + Offset(side * 58, 46);
        foot = Offset(p.sway + side * 46, 4);
      } else {
        final swing = math.sin(p.walkPhase + (side > 0 ? math.pi : 0));
        final lift = math.max(0.0, math.cos(p.walkPhase + (side > 0 ? math.pi : 0)));
        foot = Offset(
          side * (28 + p.footSpread) * (1 - p.walk * 0.6) + p.walk * p.facing * swing * 72,
          -p.hop - p.walk * lift * 34,
        );
        final end = foot + const Offset(0, -20);
        if (p.walk > 0.3) {
          knee = _joint(top, end, 168, 166, -p.facing);
        } else {
          // Standing: straight, with the knees easing apart as they crouch.
          final slack = math.max(0.0, 328 - (end - top).distance);
          knee = Offset.lerp(top, end, 0.5)! + Offset(side * (2 + slack * 0.75), 0);
        }
      }
      final kneeR = p.sit > 0.5 ? r * 1.05 : r * 0.74;
      final ankle = foot + const Offset(0, -20);
      final shape = Path.combine(PathOperation.union, limb(top, knee, r, kneeR),
          limb(knee, ankle, kneeR, r * 0.5));
      _shoe(canvas, foot, p.walk > 0.3 ? p.facing : side * 0.35);
      inked(canvas, shape, look.legs, look.line);
      canvas.save();
      canvas.clipPath(shape);
      const off = Offset(13, 4);
      final dark = Paint()..color = darker(look.legs, 0.22);
      canvas.drawPath(limb(top + off, knee + off, r, kneeR), dark);
      canvas.drawPath(limb(knee + off, ankle + off, kneeR, r * 0.5), dark);
      canvas.restore();
    }

    leg(p.facing > 0 ? -1 : 1);
    leg(p.facing > 0 ? 1 : -1);
  }

  void _shoe(Canvas canvas, Offset foot, double direction) {
    final toe = foot + Offset(direction * 22, 0);
    final shoe = Path.combine(PathOperation.union,
        limb(foot + const Offset(0, -17), foot + const Offset(0, -9), 17, 18),
        limb(foot + const Offset(0, -9), toe + const Offset(0, -7), 18, 15));
    inked(canvas, shoe, look.shoes, look.line);
    canvas.drawLine(foot + const Offset(-14, 2), toe + const Offset(11, 2),
        pen(darker(look.shoes, 0.3), 5));
  }

  void _torsoShape(Canvas canvas, Pose p, Offset hip, double time) {
    final s = _shoulder;
    final (waist, hem, drop) = switch (look.outfit) {
      Outfit.hoodie => (56.0, 63.0, 34.0),
      Outfit.apron => (56.0, 58.0, 18.0),
      Outfit.cardigan => (46.0, 60.0, 40.0),
      Outfit.jacket => (45.0, 47.0, 10.0),
      Outfit.cloak => (56.0, 62.0, 46.0),
    };
    canvas.save();
    canvas.translate(hip.dx, hip.dy);
    canvas.rotate(p.lean);
    const top = -_torso;
    Path tunic(double waist, double hem, double drop) => Path()
      ..moveTo(-20, top - 6)
      ..quadraticBezierTo(-s * 0.75, top - 2, -s - 8, top + 24)
      ..quadraticBezierTo(-s - 6, top + 70, -waist, -98)
      ..quadraticBezierTo(-waist + 1, -46, -hem, drop)
      ..quadraticBezierTo(0, drop + 14, hem, drop)
      ..quadraticBezierTo(waist - 1, -46, waist, -98)
      ..quadraticBezierTo(s + 6, top + 70, s + 8, top + 24)
      ..quadraticBezierTo(s * 0.75, top - 2, 20, top - 6)
      ..close();

    if (look.outfit == Outfit.cardigan) {
      // Pleated skirt under the knit.
      final skirt = Path()
        ..moveTo(-46, 10)
        ..lineTo(-78, 104)
        ..quadraticBezierTo(0, 122, 78, 104)
        ..lineTo(46, 10)
        ..close();
      if (p.sit < 0.5) {
        inked(canvas, skirt, look.accent, look.line);
        for (var i = -2; i <= 2; i++) {
          canvas.drawLine(Offset(i * 17, 40), Offset(i * 28, 108),
              pen(darker(look.accent, 0.35), 2.4));
        }
      }
    }

    final shape = tunic(waist, hem, drop);
    final base = look.outfit == Outfit.cloak ? const Color(0xFF6E5444) : look.top;
    inked(canvas, shape, base, look.line);
    canvas.save();
    canvas.clipPath(shape);
    final dark = Paint()
      ..color = look.outfit == Outfit.cloak ? const Color(0xFF513A30) : look.topShade;
    canvas.drawPath(
      Path()
        ..moveTo(s + 20, top)
        ..quadraticBezierTo(s * 0.45, top + 90, waist * 0.6, -70)
        ..quadraticBezierTo(waist * 0.75, -20, hem * 0.5, drop + 20)
        ..lineTo(hem + 30, drop + 20)
        ..close(),
      dark,
    );
    canvas.drawOval(
        Rect.fromCenter(center: const Offset(0, top + 4), width: 92, height: 44), dark);
    final fold = pen(look.line.withValues(alpha: 0.4), 2);
    final line = pen(look.line, 2.4);
    switch (look.outfit) {
      case Outfit.hoodie:
        canvas.drawPath(
            Path()
              ..moveTo(-38, drop - 6)
              ..lineTo(-29, -50)
              ..lineTo(29, -50)
              ..lineTo(38, drop - 6),
            line);
        final glow = Paint()..color = look.accent;
        for (var i = 0; i < 4; i++) {
          canvas.drawOval(
              Rect.fromCenter(
                  center: Offset(-17 + i * 11.0, -118 + (i.isOdd ? 2 : 0)),
                  width: 9 - i * 1.8,
                  height: 11 - i * 2.4),
              glow);
        }
        canvas.drawLine(const Offset(-50, -96), const Offset(-36, -86), fold);
      case Outfit.apron:
        final bib = Path()
          ..moveTo(-34, top + 42)
          ..lineTo(34, top + 42)
          ..quadraticBezierTo(38, -100, 60, -78)
          ..lineTo(66, drop + 30)
          ..lineTo(-66, drop + 30)
          ..lineTo(-60, -78)
          ..quadraticBezierTo(-38, -100, -34, top + 42)
          ..close();
        inked(canvas, bib, look.accent, look.line);
        canvas.drawPath(
            Path()
              ..moveTo(20, top + 42)
              ..quadraticBezierTo(22, -80, 36, drop + 30)
              ..lineTo(80, drop + 30)
              ..lineTo(40, top + 42)
              ..close(),
            Paint()..color = darker(look.accent, 0.18));
        canvas.drawLine(const Offset(-33, top + 44), const Offset(-24, top), pen(look.accent, 9));
        canvas.drawLine(const Offset(33, top + 44), const Offset(24, top), pen(look.accent, 9));
        canvas.drawRRect(
            RRect.fromRectAndRadius(const Rect.fromLTWH(-28, -62, 56, 40), const Radius.circular(8)),
            line);
        canvas.drawLine(const Offset(-64, -72), const Offset(64, -72), pen(darker(look.accent, 0.3), 5));
      case Outfit.cardigan:
        final blouse = Path()
          ..moveTo(-24, top - 10)
          ..lineTo(0, -62)
          ..lineTo(24, top - 10)
          ..close();
        canvas.drawPath(blouse, Paint()..color = const Color(0xFFFFFBF3));
        canvas.drawPath(blouse, line);
        canvas.drawLine(const Offset(0, -62), Offset(0, drop + 12), line);
        for (var i = 0; i < 3; i++) {
          canvas.drawCircle(Offset(-8, -46 + i * 27), 4, Paint()..color = look.accent);
        }
        for (final x in const [-42.0, -28.0, 30.0, 44.0]) {
          canvas.drawLine(Offset(x, -8), Offset(x * 1.12, drop + 4), fold);
        }
      case Outfit.jacket:
        final tee = Path()
          ..moveTo(-30, top - 10)
          ..quadraticBezierTo(-18, -100, -24, drop + 20)
          ..lineTo(24, drop + 20)
          ..quadraticBezierTo(18, -100, 30, top - 10)
          ..close();
        canvas.drawPath(tee, Paint()..color = look.accent);
        canvas.drawPath(tee, line);
        final bolt = Path()
          ..moveTo(5, -136)
          ..lineTo(-10, -106)
          ..lineTo(0, -106)
          ..lineTo(-6, -80)
          ..lineTo(11, -114)
          ..lineTo(1, -114)
          ..close();
        canvas.drawPath(bolt, Paint()..color = look.hairShade);
        canvas.drawLine(Offset(-50, drop - 6), Offset(50, drop - 6), pen(look.hairShade, 9));
      case Outfit.cloak:
        canvas.drawLine(const Offset(-70, -56), const Offset(70, -56), pen(const Color(0xFF33251F), 17));
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: const Offset(0, -56), width: 26, height: 22),
                const Radius.circular(5)),
            pen(look.accent, 5));
        canvas.drawLine(const Offset(-52, top + 34), const Offset(40, -62), pen(const Color(0xFF33251F), 9));
        canvas.drawLine(const Offset(0, -40), Offset(0, drop + 12), fold);
    }
    canvas.restore();
    canvas.drawPath(shape, line);
    canvas.restore();
  }

  void _collar(Canvas canvas, Pose p, Offset hip) {
    canvas.save();
    canvas.translate(hip.dx, hip.dy);
    canvas.rotate(p.lean);
    const y = -_torso;
    switch (look.outfit) {
      case Outfit.hoodie:
        for (final side in const [-1.0, 1.0]) {
          final hood = Path()
            ..moveTo(0, y + 34)
            ..quadraticBezierTo(side * 32, y + 20, side * 40, y - 22)
            ..quadraticBezierTo(side * 74, y - 14, side * 66, y + 12)
            ..quadraticBezierTo(side * 40, y + 36, 0, y + 34)
            ..close();
          inked(canvas, hood, side < 0 ? look.top : look.topShade, look.line);
          canvas.drawLine(Offset(side * 19, y + 30), Offset(side * 21, y + 98), pen(look.line, 7));
          canvas.drawLine(Offset(side * 19, y + 30), Offset(side * 21, y + 98), pen(look.accent, 4));
        }
      case Outfit.apron:
        final neckline = Path()
          ..moveTo(-24, y - 8)
          ..quadraticBezierTo(0, y + 28, 24, y - 8);
        canvas.drawPath(neckline, pen(look.line, 9));
        canvas.drawPath(neckline, pen(look.top, 5));
      case Outfit.cardigan:
        for (final side in const [-1.0, 1.0]) {
          final leaf = Path()
            ..moveTo(0, y + 12)
            ..lineTo(side * 24, y - 14)
            ..lineTo(side * 34, y + 12)
            ..lineTo(side * 14, y + 32)
            ..close();
          inked(canvas, leaf, const Color(0xFFFFFBF3), look.line);
          final bow = Path()
            ..moveTo(0, y + 20)
            ..quadraticBezierTo(side * 22, y + 6, side * 23, y + 22)
            ..quadraticBezierTo(side * 22, y + 38, 0, y + 24)
            ..close();
          inked(canvas, bow, look.accent, look.line);
        }
      case Outfit.jacket:
        // Headphones resting round the neck.
        final band = Path()
          ..moveTo(-38, y + 14)
          ..quadraticBezierTo(0, y + 44, 38, y + 14);
        canvas.drawPath(band, pen(look.line, 13));
        canvas.drawPath(band, pen(const Color(0xFF38629B), 8));
        for (final side in const [-1.0, 1.0]) {
          final cup = Path()
            ..addRRect(RRect.fromRectAndRadius(
                Rect.fromCenter(center: Offset(side * 42, y + 8), width: 24, height: 38),
                const Radius.circular(11)));
          inked(canvas, cup, look.hairShade, look.line);
        }
      case Outfit.cloak:
        final mantle = Path()
          ..moveTo(-24, y - 14)
          ..quadraticBezierTo(-70, y - 8, -_shoulder - 26, y + 40)
          ..quadraticBezierTo(-60, y + 62, 0, y + 44)
          ..quadraticBezierTo(60, y + 62, _shoulder + 26, y + 40)
          ..quadraticBezierTo(70, y - 8, 24, y - 14)
          ..quadraticBezierTo(0, y + 12, -24, y - 14)
          ..close();
        inked(canvas, mantle, look.top, look.line);
        shade(
            canvas,
            mantle,
            Path()
              ..moveTo(14, y - 20)
              ..quadraticBezierTo(24, y + 20, 10, y + 60)
              ..lineTo(120, y + 70)
              ..lineTo(110, y - 20)
              ..close(),
            look.topShade);
        canvas.drawCircle(Offset(0, y + 26), 12, Paint()..color = look.line);
        canvas.drawCircle(Offset(0, y + 26), 9.5, Paint()..color = look.accent);
        canvas.drawCircle(Offset(0, y + 26), 4, Paint()..color = const Color(0xFFFFE6A8));
    }
    canvas.restore();
  }

  void _cape(Canvas canvas, Pose p, Offset Function(double, double) body, double time) {
    if (p.sit > 0.5) return;
    final flow = math.sin(time * 1.4) * 7 - p.walk * p.facing * 34;
    final a = body(-_shoulder - 14, -_torso + 26);
    final b = body(_shoulder + 14, -_torso + 26);
    final cape = Path()
      ..moveTo(a.dx, a.dy)
      ..quadraticBezierTo(a.dx - 26, -300, a.dx - 22 + flow, -96)
      ..quadraticBezierTo(-40 + flow, -66, flow, -92)
      ..quadraticBezierTo(44 + flow, -64, b.dx + 22 + flow, -96)
      ..quadraticBezierTo(b.dx + 26, -300, b.dx, b.dy)
      ..close();
    inked(canvas, cape, look.topShade, look.line);
    for (final x in const [-62.0, -20.0, 34.0, 70.0]) {
      canvas.drawLine(Offset(x, -330), Offset(x * 1.15 + flow, -104),
          pen(look.line.withValues(alpha: 0.35), 3));
    }
  }
}
