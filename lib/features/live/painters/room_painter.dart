import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../engine/activity.dart';
import '../models/character.dart';
import 'ink.dart';
import 'prop_painter.dart';

enum DayPart {
  day,
  dusk,
  night;

  static DayPart at(DateTime time) => switch (time.hour) {
        >= 7 && < 17 => day,
        >= 17 && < 20 || 5 || 6 => dusk,
        _ => night,
      };
}

/// A character's flat: kitchen, window, open floor, sofa and desk in a row.
///
/// Everything that never moves is baked into one image, so a frame costs a
/// single textured rectangle plus the character. It is baked slightly soft,
/// which doubles as the shallow focus of a phone camera.
class RoomPainter {
  RoomPainter(this.character, this.part);

  final Character character;
  final DayPart part;

  static const Rect bounds = Rect.fromLTRB(-1080, -1060, 1400, 260);
  static const double _bake = 1.3;
  static const double _floorLine = -128;
  static const double counterTop = -334;

  RoomStyle get _r => character.room;
  Color get _ink => darker(_r.wood, 0.72);

  ui.Image? _image;

  void dispose() => _image?.dispose();

  void paintBack(Canvas canvas, double time) {
    final image = _image ??= _render();
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      bounds,
      Paint()..filterQuality = FilterQuality.medium,
    );
    _moving(canvas, time);
  }

  ui.Image _render() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(_bake)
      ..translate(-bounds.left, -bounds.top);
    _wall(canvas);
    _kitchenBack(canvas);
    _window(canvas);
    _middle(canvas);
    _sofa(canvas);
    _study(canvas);
    _lightPools(canvas);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
        (bounds.width * _bake).round(), (bounds.height * _bake).round());
    picture.dispose();
    return image;
  }

  void _box(Canvas canvas, Rect rect, Color color, {double radius = 6, double line = 5}) {
    inked(canvas, Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius))),
        color, _ink, line);
  }

  void _wall(Canvas canvas) {
    final wall = Rect.fromLTRB(bounds.left, bounds.top, bounds.right, _floorLine);
    canvas.drawRect(wall, Paint()..color = _r.wall);
    final shadePaint = Paint()..color = _r.wallShade;
    switch (_r.pattern) {
      case WallStyle.plain:
        for (var x = bounds.left + 40; x < bounds.right; x += 120) {
          for (var y = -1000.0; y < -170; y += 120) {
            final odd = ((y + 1000) / 120).round().isOdd;
            canvas.drawCircle(Offset(x + (odd ? 60 : 0), y), 5, shadePaint);
          }
        }
      case WallStyle.tiles:
        for (var y = -560.0; y < _floorLine; y += 44) {
          canvas.drawLine(Offset(bounds.left, y), Offset(-340, y), pen(_r.wallShade, 3));
          final odd = ((y + 560) / 44).round().isOdd;
          for (var x = bounds.left + (odd ? 36 : 0); x < -340; x += 72) {
            canvas.drawLine(Offset(x, y), Offset(x, y + 44), pen(_r.wallShade, 3));
          }
        }
        canvas.drawLine(Offset(bounds.left, -562), const Offset(-340, -562), pen(_r.wood, 10));
      case WallStyle.panels:
        canvas.drawRect(Rect.fromLTRB(bounds.left, -470, bounds.right, _floorLine), shadePaint);
        for (var x = bounds.left; x < bounds.right; x += 130) {
          canvas.drawRect(Rect.fromLTWH(x + 14, -440, 102, 280), pen(darker(_r.wallShade, 0.16), 4));
        }
        canvas.drawLine(Offset(bounds.left, -472), Offset(bounds.right, -472), pen(lighter(_r.wall, 0.2), 9));
      case WallStyle.stripes:
        for (var x = bounds.left; x < bounds.right; x += 96) {
          canvas.drawRect(Rect.fromLTRB(x, bounds.top, x + 40, _floorLine), shadePaint);
        }
      case WallStyle.stone:
        final random = math.Random(4);
        for (var y = -1060.0; y < _floorLine; y += 74) {
          var x = bounds.left - random.nextDouble() * 80;
          while (x < bounds.right) {
            final w = 100 + random.nextDouble() * 90;
            canvas.drawRRect(
                RRect.fromRectAndRadius(Rect.fromLTWH(x + 4, y + 4, w - 8, 66), const Radius.circular(16)),
                Paint()
                  ..color = Color.lerp(_r.wall, _r.wallShade, 0.25 + random.nextDouble() * 0.75)!);
            x += w;
          }
        }
    }
    // Floor boards run toward the camera.
    canvas.drawRect(Rect.fromLTRB(bounds.left, _floorLine, bounds.right, bounds.bottom),
        Paint()..color = _r.floor);
    for (var x = -1700.0; x < 2000; x += 92) {
      canvas.drawLine(Offset(x * 0.86, _floorLine), Offset(x, bounds.bottom),
          pen(darker(_r.floor, 0.2), 3));
    }
    canvas.drawRect(Rect.fromLTRB(bounds.left, _floorLine - 26, bounds.right, _floorLine),
        Paint()..color = lighter(_r.wood, 0.25));
    canvas.drawLine(Offset(bounds.left, _floorLine), Offset(bounds.right, _floorLine), pen(_ink, 5));
  }

  // ------------------------------------------------------------------ kitchen
  void _kitchenBack(Canvas canvas) {
    _box(canvas, const Rect.fromLTRB(-1020, -720, -860, -128), lighter(_r.fabric, 0.35), radius: 22);
    canvas.drawLine(const Offset(-1018, -500), const Offset(-862, -500), pen(_ink, 5));
    canvas.drawLine(const Offset(-884, -590), const Offset(-884, -530), pen(_ink, 9));
    canvas.drawLine(const Offset(-884, -470), const Offset(-884, -380), pen(_ink, 9));
    for (final (x, y, c) in const [
      (-985.0, -670.0, Color(0xFFFFD25E)),
      (-950.0, -640.0, Color(0xFFFF8B7B)),
      (-990.0, -610.0, Color(0xFFFFFBF0)),
    ]) {
      canvas.drawRect(Rect.fromLTWH(x, y, 24, 24), Paint()..color = c);
    }
    _box(canvas, const Rect.fromLTRB(-840, -352, -350, -128), _r.wood);
    for (var x = -824.0; x < -370; x += 118) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(x, -308, 104, 160), const Radius.circular(6)),
          pen(darker(_r.wood, 0.35), 4));
      canvas.drawCircle(Offset(x + 88, -236), 6, Paint()..color = _r.glow);
    }
    _box(canvas, const Rect.fromLTRB(-850, -372, -340, -346), lighter(_r.wood, 0.55), radius: 4);
    // Shelves of jars, plates and cups.
    for (final y in const [-770.0, -640.0]) {
      _box(canvas, Rect.fromLTRB(-800, y, -400, y + 16), lighter(_r.wood, 0.15), radius: 3);
    }
    const jars = [Color(0xFFE0703F), Color(0xFFF0C040), Color(0xFF7FA05A), Color(0xFFB7584E), Color(0xFFF2E3C9)];
    for (var i = 0; i < 5; i++) {
      final x = -782.0 + i * 46;
      _box(canvas, Rect.fromLTWH(x, -704, 32, 64), jars[i], radius: 8, line: 4);
      _box(canvas, Rect.fromLTWH(x + 2, -714, 28, 13), _r.wood, radius: 4, line: 4);
    }
    for (var i = 0; i < 4; i++) {
      _box(canvas, Rect.fromLTWH(-540 + i * 33, -682, 26, 42), i.isOdd ? _r.fabric : _r.rug, radius: 8, line: 4);
    }
    for (var i = 0; i < 3; i++) {
      _box(canvas, Rect.fromLTWH(-770 + i * 10, -784 - i * 9, 96 - i * 20, 13),
          const Color(0xFFFBF3E6), radius: 6, line: 4);
    }
    _plant(canvas, const Offset(-450, -770), 0.6);
    // Hanging pans.
    canvas.drawLine(const Offset(-800, -545), const Offset(-430, -545), pen(_ink, 7));
    for (final (x, size) in const [(-740.0, 30.0), (-655.0, 24.0), (-585.0, 19.0)]) {
      canvas.drawLine(Offset(x, -545), Offset(x, -500), pen(_ink, 8));
      inked(canvas, Path()..addOval(Rect.fromCircle(center: Offset(x, -500 + size), radius: size)),
          const Color(0xFF5B5662), _ink);
    }
  }

  // ------------------------------------------------------------------- window
  void _window(Canvas canvas) {
    const frame = Rect.fromLTRB(-320, -860, -30, -390);
    final sky = switch (part) {
      DayPart.day => const [Color(0xFF7CC6F2), Color(0xFFDDF3FA)],
      DayPart.dusk => const [Color(0xFF7A5AA8), Color(0xFFFF9E7A), Color(0xFFFFD79A)],
      DayPart.night => const [Color(0xFF14193F), Color(0xFF38407C)],
    };
    canvas.drawRect(
        frame,
        Paint()
          ..shader = LinearGradient(
                  begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: sky)
              .createShader(frame));
    canvas.save();
    canvas.clipRect(frame);
    if (part == DayPart.day) {
      final cloud = Paint()..color = const Color(0xF2FFFFFF);
      for (final (x, y, s) in const [(-250.0, -760.0, 1.0), (-100.0, -690.0, 0.7)]) {
        for (var i = 0; i < 4; i++) {
          canvas.drawCircle(Offset(x + i * 26 * s, y - (i == 1 || i == 2 ? 13 : 0) * s), 25 * s, cloud);
        }
      }
    } else {
      canvas.drawCircle(Offset(-105, part == DayPart.night ? -775 : -560), 34,
          Paint()..color = const Color(0xFFFFF0C4));
    }
    final random = math.Random(8);
    final city = Color.lerp(sky.last, const Color(0xFF2B2A55), part == DayPart.day ? 0.35 : 0.75)!;
    for (var x = -325.0; x < -20; x += 42) {
      final h = 60 + random.nextDouble() * 110;
      canvas.drawRect(Rect.fromLTRB(x, -390 - h, x + 40, -390), Paint()..color = city);
      if (part != DayPart.day) {
        for (var i = 0; i < 5; i++) {
          canvas.drawRect(
              Rect.fromLTWH(x + 6 + random.nextInt(3) * 10, -380 - random.nextDouble() * (h - 20), 5, 7),
              Paint()..color = const Color(0xFFFFD98A));
        }
      }
    }
    canvas.restore();
    final wood = lighter(_r.wood, 0.4);
    canvas.drawRect(frame, pen(_ink, 24));
    canvas.drawRect(frame, pen(wood, 15));
    for (final (a, b) in const [
      (Offset(-175, -860), Offset(-175, -390)),
      (Offset(-320, -650), Offset(-30, -650)),
    ]) {
      canvas.drawLine(a, b, pen(_ink, 15));
      canvas.drawLine(a, b, pen(wood, 8));
    }
    for (final side in const [-1.0, 1.0]) {
      final x = side < 0 ? -320.0 : -30.0;
      final curtain = Path()
        ..moveTo(x + side * 58, -900)
        ..lineTo(x - side * 46, -900)
        ..quadraticBezierTo(x - side * 38, -640, x + side * 10, -540)
        ..quadraticBezierTo(x + side * 2, -420, x + side * 6, -330)
        ..lineTo(x + side * 58, -330)
        ..close();
      inked(canvas, curtain, _r.fabric, _ink);
      for (var i = 0; i < 3; i++) {
        canvas.drawLine(Offset(x + side * (6 + i * 16), -880), Offset(x + side * (20 + i * 12), -345),
            pen(darker(_r.fabric, 0.2), 4));
      }
    }
    canvas.drawLine(const Offset(-400, -902), const Offset(50, -902), pen(_ink, 14));
    canvas.drawLine(const Offset(-400, -902), const Offset(50, -902), pen(_r.glow, 6));
    _box(canvas, const Rect.fromLTRB(-352, -386, 2, -364), wood, radius: 4);
    _plant(canvas, const Offset(-290, -386), 0.8);
    _plant(canvas, const Offset(-225, -386), 0.55);
    _plant(canvas, const Offset(-345, -110), 1.7);
  }

  void _plant(Canvas canvas, Offset at, double s) {
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.scale(s);
    const greens = [Color(0xFF4E9468), Color(0xFF6DB37A), Color(0xFF3D7D5C)];
    for (var i = 0; i < 7; i++) {
      final angle = -math.pi / 2 + (i - 3) * 0.36;
      final tip = Offset(0, -46) + Offset.fromDirection(angle, 72 - (i - 3).abs() * 7);
      final side = Offset.fromDirection(angle + math.pi / 2, 15);
      final middle = Offset.lerp(const Offset(0, -46), tip, 0.55)!;
      final leaf = Path()
        ..moveTo(0, -42)
        ..quadraticBezierTo(middle.dx + side.dx, middle.dy + side.dy, tip.dx, tip.dy)
        ..quadraticBezierTo(middle.dx - side.dx, middle.dy - side.dy, 0, -42)
        ..close();
      inked(canvas, leaf, greens[i % 3], _ink, 4);
    }
    inked(
        canvas,
        Path()
          ..moveTo(-27, -46)
          ..lineTo(27, -46)
          ..lineTo(19, 0)
          ..lineTo(-19, 0)
          ..close(),
        _r.rug,
        _ink);
    canvas.restore();
  }

  // ------------------------------------------------------------------- middle
  void _middle(Canvas canvas) {
    final rug = Path()
      ..addOval(Rect.fromCenter(center: Offset(Spot.middle.x, 40), width: 560, height: 170));
    canvas.drawPath(rug, Paint()..color = darker(_r.rug, 0.18));
    canvas.drawOval(Rect.fromCenter(center: Offset(Spot.middle.x, 38), width: 520, height: 150),
        Paint()..color = _r.rug);
    canvas.drawOval(Rect.fromCenter(center: Offset(Spot.middle.x, 38), width: 430, height: 116),
        pen(_r.fabric, 9));
    // Something on the wall that could only be theirs.
    final accent = character.accent;
    switch (character.id) {
      case 'vyra':
        for (final (x, y, w, h, c) in const [
          (75.0, -770.0, 92.0, 118.0, Color(0xFFFFC9A8)),
          (182.0, -800.0, 74.0, 74.0, Color(0xFFA9D8E8)),
          (184.0, -706.0, 110.0, 80.0, Color(0xFFF4E6A8)),
        ]) {
          _box(canvas, Rect.fromLTWH(x, y, w, h), const Color(0xFFFFFAF2), radius: 3);
          final art = Rect.fromLTWH(x + 9, y + 9, w - 18, h - 18);
          canvas.drawRect(art, Paint()..color = c);
          canvas.drawCircle(art.center, art.shortestSide * 0.27, Paint()..color = accent);
          canvas.drawLine(art.bottomLeft + const Offset(4, -8), art.bottomRight + const Offset(-4, -8),
              pen(_r.wallShade, 6));
        }
      case 'kaito':
        _box(canvas, const Rect.fromLTRB(60, -800, 270, -600), const Color(0xFF3B4A43), line: 14);
        final chalk = pen(const Color(0xFFF5F0E2), 4);
        for (var i = 0; i < 4; i++) {
          canvas.drawLine(Offset(86, -716 + i * 27), Offset(180 + (i * 37) % 50, -716 + i * 27), chalk);
        }
        canvas.drawArc(const Rect.fromLTWH(100, -776, 74, 60), 0, math.pi, true, chalk);
      case 'mirei':
        _box(canvas, const Rect.fromLTRB(50, -820, 280, -590), const Color(0xFF1D2A4D), radius: 4);
        const c = Offset(165, -705);
        for (final r in const [32.0, 62.0, 92.0]) {
          canvas.drawCircle(c, r, pen(const Color(0x88D8B45E), 2.4));
        }
        final random = math.Random(3);
        Offset? last;
        for (var i = 0; i < 15; i++) {
          final q = c + Offset.fromDirection(random.nextDouble() * 6.28, 20 + random.nextDouble() * 74);
          canvas.drawCircle(q, 2 + random.nextDouble() * 3.4, Paint()..color = const Color(0xFFFFEFC0));
          if (last != null && i % 4 != 0) canvas.drawLine(last, q, pen(const Color(0x66FFEFC0), 1.6));
          last = q;
        }
      case 'sora':
        for (var i = 0; i < 3; i++) {
          final c = Offset(80 + i * 88.0, -720 + (i.isOdd ? -46 : 0));
          canvas.drawCircle(c, 40, Paint()..color = const Color(0xFF2E2A36));
          canvas.drawCircle(c, 29, pen(const Color(0xFF544E60), 2.5));
          canvas.drawCircle(c, 14, Paint()..color = [accent, _r.rug, _r.fabric][i]);
          canvas.drawCircle(c, 3, Paint()..color = _r.wall);
        }
      default:
        _box(canvas, const Rect.fromLTRB(40, -800, 290, -610), const Color(0xFFE7D3A5), radius: 3);
        final route = pen(const Color(0xFF8A5A36), 4);
        canvas.drawPath(
            Path()
              ..moveTo(62, -640)
              ..cubicTo(120, -770, 160, -610, 196, -710)
              ..quadraticBezierTo(230, -780, 268, -760),
            route);
        for (final q in const [Offset(62, -640), Offset(144, -680), Offset(196, -710), Offset(268, -760)]) {
          canvas.drawCircle(q, 8, Paint()..color = _r.fabric);
        }
        canvas.drawCircle(const Offset(92, -758), 19, route);
        canvas.drawLine(const Offset(92, -784), const Offset(92, -732), route);
    }
  }

  // --------------------------------------------------------------------- sofa
  void _sofa(Canvas canvas) {
    final x = Spot.sofa.x;
    final dark = darker(_r.fabric, 0.2);
    canvas.drawOval(Rect.fromCenter(center: Offset(x, -22), width: 540, height: 46),
        Paint()..color = const Color(0x33000000));
    _box(canvas, Rect.fromLTRB(x - 220, -420, x + 220, -170), _r.fabric, radius: 44);
    canvas.drawLine(Offset(x, -404), Offset(x, -230), pen(dark, 5));
    _box(canvas, Rect.fromLTRB(x - 226, -222, x + 226, -84), lighter(_r.fabric, 0.12), radius: 22);
    canvas.drawLine(Offset(x, -216), Offset(x, -92), pen(dark, 5));
    for (final side in const [-1.0, 1.0]) {
      _box(canvas, Rect.fromCenter(center: Offset(x + side * 236, -176), width: 74, height: 210),
          _r.fabric, radius: 32);
      canvas.drawLine(Offset(x + side * 200, -70), Offset(x + side * 206, -34), pen(_ink, 16));
    }
    canvas.save();
    canvas.translate(x + 152, -262);
    canvas.rotate(0.2);
    _box(canvas, const Rect.fromLTRB(-44, -40, 44, 40), _r.rug, radius: 15);
    canvas.drawCircle(Offset.zero, 13, Paint()..color = character.accent);
    canvas.restore();
    // Floor lamp.
    final pole = x - 306;
    canvas.drawLine(Offset(pole, -620), Offset(pole, -46), pen(_ink, 11));
    canvas.drawOval(Rect.fromCenter(center: Offset(pole, -44), width: 92, height: 22), Paint()..color = _ink);
    inked(
        canvas,
        Path()
          ..moveTo(pole - 36, -706)
          ..lineTo(pole + 36, -706)
          ..lineTo(pole + 62, -606)
          ..lineTo(pole - 62, -606)
          ..close(),
        part == DayPart.day ? lighter(_r.glow, 0.35) : _r.glow,
        _ink);
  }

  // --------------------------------------------------------------- study nook
  void _study(Canvas canvas) {
    const shelf = Rect.fromLTRB(1090, -860, 1350, -128);
    _box(canvas, shelf, _r.wood, radius: 6, line: 8);
    final random = math.Random(character.id.length * 7);
    final spines = [_r.fabric, _r.rug, character.accent, const Color(0xFF4E7F8C), const Color(0xFFE8D3A6), const Color(0xFFB4524B)];
    for (var row = 0; row < 5; row++) {
      final base = -720.0 + row * 145;
      canvas.drawRect(Rect.fromLTRB(1104, base - 126, 1336, base), Paint()..color = darker(_r.wood, 0.45));
      var at = 1110.0;
      while (at < 1296) {
        if (random.nextDouble() < 0.14) {
          at += 34;
          continue;
        }
        final w = 15 + random.nextDouble() * 15;
        final h = 74 + random.nextDouble() * 42;
        _box(canvas, Rect.fromLTWH(at, base - h, w, h), spines[random.nextInt(6)], radius: 2, line: 3);
        at += w + 3;
      }
      canvas.drawLine(Offset(1098, base), Offset(1342, base), pen(_ink, 9));
    }
    _box(canvas, const Rect.fromLTRB(810, -780, 1050, -570), const Color(0xFFCB9B68), radius: 5, line: 9);
    const notes = [Color(0xFFFFE07A), Color(0xFFFFFAF0), Color(0xFFA7DDD0), Color(0xFFFFB3A0), Color(0xFFFFFAF0)];
    for (var i = 0; i < 5; i++) {
      canvas.save();
      canvas.translate(850 + (i % 3) * 78, -736 + (i ~/ 3) * 88);
      canvas.rotate((i.isEven ? 1 : -1) * 0.07);
      canvas.drawRect(const Rect.fromLTWH(-24, -20, 54, 60), Paint()..color = notes[i]);
      for (var l = 0; l < 3; l++) {
        canvas.drawLine(Offset(-14, 1 + l * 12), Offset(18 - l * 5, 1 + l * 12), pen(const Color(0x66403050), 2.6));
      }
      canvas.drawCircle(const Offset(3, -13), 4.5, Paint()..color = _r.fabric);
      canvas.restore();
    }
  }

  void _lightPools(Canvas canvas) {
    if (part == DayPart.day) {
      canvas.drawPath(
          Path()
            ..moveTo(-300, _floorLine + 14)
            ..lineTo(-40, _floorLine + 14)
            ..lineTo(150, 170)
            ..lineTo(-190, 170)
            ..close(),
          Paint()..color = const Color(0x38FFF3C8));
      return;
    }
    // Evening settles over everything, then the lamps push it back.
    canvas.drawRect(bounds, Paint()..color = part == DayPart.night ? const Color(0x73151538) : const Color(0x33522A55));
    for (final (at, radius) in [
      (Offset(Spot.sofa.x - 306, -620), 560.0),
      (const Offset(-600, -590), 440.0),
      (const Offset(1040, -480), 420.0),
    ]) {
      final area = Rect.fromCircle(center: at, radius: radius);
      canvas.drawCircle(
          at,
          radius,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = RadialGradient(colors: [
              _r.glow.withValues(alpha: 0.42),
              _r.glow.withValues(alpha: 0.14),
              _r.glow.withValues(alpha: 0),
            ], stops: const [0, 0.45, 1]).createShader(area));
    }
  }

  // ------------------------------------------------------------ moving details
  void _moving(Canvas canvas, double time) {
    // String lights above the sofa.
    const from = Offset(330, -872);
    for (var i = 0; i <= 12; i++) {
      final at = from + Offset(i * 34.0, math.sin(i / 12 * math.pi) * 52);
      final twinkle = 0.6 + 0.4 * math.sin(time * 1.7 + i * 2.1);
      canvas.drawCircle(at, 15, Paint()..color = _r.glow.withValues(alpha: 0.2 * twinkle));
      canvas.drawCircle(at, 5.5, Paint()..color = lighter(_r.glow, 0.5).withValues(alpha: 0.6 + 0.4 * twinkle));
    }
    if (part == DayPart.night) {
      for (var i = 0; i < 12; i++) {
        final star = 0.35 + 0.65 * math.sin(time * 1.3 + i * 1.9).abs();
        canvas.drawCircle(Offset(-305 + (i * 71) % 260, -840 + (i * 47) % 170), 2.4,
            Paint()..color = Colors.white.withValues(alpha: star));
      }
    }
    _pet(canvas, time);
  }

  /// A cat dozes in front of the sofa. Taren's is an ember fox called Wick.
  void _pet(Canvas canvas, double time) {
    final fox = character.id == 'taren';
    final fur = switch (character.id) {
      'taren' => const Color(0xFFFF8A3D),
      'kaito' => const Color(0xFFF1A65B),
      'mirei' => const Color(0xFF4A4652),
      'sora' => const Color(0xFFFFF3E3),
      _ => const Color(0xFFD9D3E6),
    };
    canvas.save();
    canvas.translate(Spot.sofa.x - 142, 26);
    if (fox) {
      final glow = Rect.fromCircle(center: const Offset(0, -20), radius: 130);
      canvas.drawCircle(
          glow.center,
          130,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = RadialGradient(colors: [
              Color.fromRGBO(255, 138, 61, 0.45 + 0.08 * math.sin(time * 3)),
              const Color(0x00FF8A3D),
            ]).createShader(glow));
    }
    final breath = 1 + math.sin(time * 1.5) * 0.025;
    final swish = math.sin(time * 0.9) * 16;
    final tail = Path()
      ..moveTo(46, -10)
      ..quadraticBezierTo(98, 0, 92 + swish * 0.4, -44 - swish.abs());
    canvas.drawPath(tail, pen(_ink, fox ? 34 : 19));
    canvas.drawPath(tail, pen(fur, fox ? 27 : 13));
    canvas.save();
    canvas.scale(1, breath);
    inked(canvas, Path()..addOval(const Rect.fromLTRB(-58, -56, 64, 8)), fur, _ink);
    canvas.restore();
    final head = Path()..addOval(const Rect.fromLTRB(-88, -66, -22, -8));
    final twitch = math.sin(time * 0.8) > 0.96 ? 5.0 : 0.0;
    for (final x in const [-76.0, -36.0]) {
      final ear = Path()
        ..moveTo(x - 13, -48)
        ..lineTo(x + (x < -50 ? -7 : 7), (fox ? -96 : -84) + twitch)
        ..lineTo(x + 13, -52)
        ..close();
      inked(canvas, ear, fox ? const Color(0xFFD95F24) : darker(fur, 0.15), _ink);
    }
    inked(canvas, head, fur, _ink);
    for (final x in const [-70.0, -42.0]) {
      canvas.drawArc(Rect.fromCenter(center: Offset(x, -38), width: 13, height: 9), 0, math.pi, false, pen(_ink, 3.4));
    }
    canvas.drawCircle(const Offset(-56, -29), 3.2, Paint()..color = _ink);
    canvas.restore();
  }

  // ----------------------------------------------- furniture nearer than them
  void paintFront(Canvas canvas, Activity activity, bool settled, double time) {
    _island(canvas, activity, settled, time);
    _desk(canvas, activity, settled, time);
  }

  void _counter(Canvas canvas, double x, double half, Color body, Color top) {
    canvas.drawOval(Rect.fromCenter(center: Offset(x, 98), width: half * 2.2, height: 44),
        Paint()..color = const Color(0x40000000));
    _box(canvas, Rect.fromLTRB(x - half + 14, counterTop + 26, x + half - 14, 96), body, radius: 8);
    _box(canvas, Rect.fromLTRB(x - half, counterTop - 6, x + half, counterTop + 34), top, radius: 9);
    canvas.drawLine(Offset(x - half + 10, counterTop + 22), Offset(x + half - 10, counterTop + 22),
        pen(darker(top, 0.22), 8));
  }

  void _island(Canvas canvas, Activity activity, bool settled, double time) {
    final x = Spot.kitchen.x;
    _counter(canvas, x, 250, darker(_r.wood, 0.12), lighter(_r.wood, 0.62));
    for (var i = -2; i <= 2; i++) {
      canvas.drawLine(Offset(x + i * 90, counterTop + 52), Offset(x + i * 90, 88), pen(darker(_r.wood, 0.4), 4));
    }
    // The pot shares its place with a chopping board.
    if (activity == Activity.chop) {
      _box(canvas, Rect.fromLTRB(x - 84, counterTop - 14, x + 74, counterTop + 6), const Color(0xFFD69A5C), radius: 6);
      for (var i = 0; i < 5; i++) {
        inked(canvas, Path()..addOval(Rect.fromCenter(center: Offset(x - 66 + i * 13, counterTop - 20), width: 17, height: 16)),
            const Color(0xFFFF9142), _ink, 3.4);
      }
      inked(canvas, limb(Offset(x + 2, counterTop - 24), Offset(x + 56, counterTop - 21), 11, 5),
          const Color(0xFFFF9142), _ink, 4);
    } else {
      if (activity == Activity.cook && settled) {
        paintSteam(canvas, Offset(x + 34, counterTop - 74), time, 1.5);
      }
      const pot = Color(0xFFE36A4A);
      final body = Path()
        ..addRRect(RRect.fromRectAndCorners(
            Rect.fromLTRB(x - 32, counterTop - 62, x + 100, counterTop + 8),
            bottomLeft: const Radius.circular(24), bottomRight: const Radius.circular(24),
            topLeft: const Radius.circular(6), topRight: const Radius.circular(6)));
      for (final side in const [-1.0, 1.0]) {
        canvas.drawLine(Offset(x + 34 + side * 70, counterTop - 42), Offset(x + 34 + side * 84, counterTop - 42), pen(_ink, 15));
      }
      inked(canvas, body, pot, _ink);
      canvas.drawLine(Offset(x - 18, counterTop - 44), Offset(x - 18, counterTop - 14), pen(lighter(pot, 0.5), 7));
      canvas.drawLine(Offset(x - 32, counterTop - 62), Offset(x + 100, counterTop - 62), pen(_ink, 13));
      canvas.drawLine(Offset(x - 32, counterTop - 62), Offset(x + 100, counterTop - 62), pen(lighter(pot, 0.2), 7));
    }
    // Fruit bowl.
    for (final (dx, dy, c) in const [
      (-196.0, -34.0, Color(0xFFE5484D)), (-168.0, -40.0, Color(0xFFF2B63C)), (-142.0, -34.0, Color(0xFF7DB860)),
    ]) {
      inked(canvas, Path()..addOval(Rect.fromCircle(center: Offset(x + dx, counterTop + dy), radius: 19)), c, _ink, 4);
    }
    inked(
        canvas,
        Path()
          ..moveTo(x - 222, counterTop - 32)
          ..lineTo(x - 116, counterTop - 32)
          ..quadraticBezierTo(x - 130, counterTop + 6, x - 169, counterTop + 6)
          ..quadraticBezierTo(x - 208, counterTop + 6, x - 222, counterTop - 32)
          ..close(),
        const Color(0xFFF6EDE0),
        _ink);
  }

  void _desk(Canvas canvas, Activity activity, bool settled, double time) {
    final x = Spot.desk.x;
    _counter(canvas, x, 236, _r.wood, lighter(_r.wood, 0.3));
    for (final side in const [-1.0, 1.0]) {
      for (var i = 0; i < 2; i++) {
        final drawer = Rect.fromCenter(center: Offset(x + side * 150, -240 + i * 128), width: 118, height: 104);
        canvas.drawRRect(RRect.fromRectAndRadius(drawer, const Radius.circular(7)), pen(darker(_r.wood, 0.42), 4));
        canvas.drawLine(drawer.center + const Offset(-14, -24), drawer.center + const Offset(14, -24), pen(_r.glow, 7));
      }
    }
    if (activity == Activity.laptop) {
      _box(canvas, Rect.fromLTRB(x - 72, counterTop - 88, x + 72, counterTop + 2), const Color(0xFFD5D9E3), radius: 9);
      canvas.drawCircle(Offset(x, counterTop - 42), 11, Paint()..color = character.accent);
      if (settled) {
        final area = Rect.fromCircle(center: Offset(x, counterTop - 170), radius: 150);
        canvas.drawCircle(area.center, 150,
            Paint()
              ..blendMode = BlendMode.plus
              ..shader = const RadialGradient(colors: [Color(0x2E9CC8FF), Color(0x009CC8FF)]).createShader(area));
      }
    } else {
      for (final side in const [-1.0, 1.0]) {
        final page = Path()
          ..moveTo(x, counterTop - 6)
          ..quadraticBezierTo(x + side * 40, counterTop - 22, x + side * 84, counterTop - 10)
          ..lineTo(x + side * 92, counterTop + 8)
          ..quadraticBezierTo(x + side * 44, counterTop - 4, x, counterTop + 12)
          ..close();
        inked(canvas, page, const Color(0xFFFFFBF2), _ink, 4);
      }
    }
    // Books, a pen pot and the lamp.
    var y = counterTop - 4;
    for (final (w, c) in [(98.0, _r.fabric), (84.0, character.accent), (90.0, const Color(0xFF4E7F8C))]) {
      _box(canvas, Rect.fromLTRB(x - 168 - w / 2, y - 19, x - 168 + w / 2, y), c, radius: 4, line: 4);
      y -= 21;
    }
    const pens = [Color(0xFFE5484D), Color(0xFFF2B63C), Color(0xFF4FB3E8)];
    for (var i = 0; i < 3; i++) {
      canvas.drawLine(Offset(x + 120 + i * 9, counterTop - 30), Offset(x + 113 + i * 16, counterTop - 74 + i * 5), pen(pens[i], 7));
    }
    _box(canvas, Rect.fromLTRB(x + 108, counterTop - 44, x + 150, counterTop), _r.rug, radius: 6, line: 4);
    canvas.drawLine(Offset(x + 200, counterTop - 4), Offset(x + 212, counterTop - 120), pen(_ink, 9));
    canvas.drawLine(Offset(x + 212, counterTop - 120), Offset(x + 170, counterTop - 172), pen(_ink, 9));
    final shadeOfLamp = Path()
      ..moveTo(x + 180, counterTop - 192)
      ..lineTo(x + 196, counterTop - 164)
      ..lineTo(x + 146, counterTop - 124)
      ..lineTo(x + 124, counterTop - 162)
      ..close();
    inked(canvas, shadeOfLamp, character.accent, _ink);
  }

  /// Tints the finished picture so character and room share one light.
  void paintMood(Canvas canvas, double x) {
    if (part == DayPart.day) return;
    final area = Rect.fromCircle(center: Offset(x + 120, -700), radius: 820);
    canvas.drawRect(
        bounds,
        Paint()
          ..shader = RadialGradient(colors: [
            _r.glow.withValues(alpha: 0.10),
            Color.fromRGBO(18, 16, 50, part == DayPart.night ? 0.26 : 0.13),
          ]).createShader(area));
  }
}
