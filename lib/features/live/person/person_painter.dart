import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'person_art.dart';
import 'person_body.dart';

/// Draws the portrait as if it were alive.
///
/// The photograph is stretched over a light mesh that the pose bends: near
/// parts of the face travel further than far ones, so it reads as a head
/// turning rather than a picture sliding. Mouth and eyes are real photographs
/// blended together, carried along on the same mesh.
class PersonPainter {
  PersonPainter(this.art) {
    _body = _Mesh(Offset.zero & art.size, 22, 34);
    _mouth = _Mesh(art.mouth.rect, art.mouth.across, art.mouth.down);
    _eyes = _Mesh(art.eyes.rect, art.eyes.across, art.eyes.down);
    _bodyTexture = _texture(art.person);
    _mouthTexture = _texture(art.mouth.image);
    _eyeTexture = _texture(art.eyes.image);
  }

  final PersonArt art;
  late final _Mesh _body, _mouth, _eyes;
  late final Shader _bodyTexture, _mouthTexture, _eyeTexture;

  static final _identity = Float64List.fromList(
      [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);

  static Shader _texture(Image image) => ImageShader(
      image, TileMode.clamp, TileMode.clamp, _identity,
      filterQuality: FilterQuality.medium);

  static double _smooth(double a, double b, double x) {
    final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  /// Where a point of the photograph is right now.
  Offset place(Offset p, PersonPose pose) {
    final face = art.face;
    final centre = face.center;
    final rx = face.width / 2, ry = face.height / 2;
    final head = 1 - _smooth(art.chin, art.shoulder, p.dy);
    var x = p.dx, y = p.dy;

    // Depth: the nose is close to us, the ears are not.
    final ex = (x - centre.dx) / rx, ey = (y - centre.dy) / ry;
    final far = (ex * ex + ey * ey) / 2.4;
    final near = far < 1 ? (1 - far) * (1 - far) : 0.0;
    x += pose.yaw * rx * (1.25 * near + 0.42 * head);
    y += pose.pitch * ry * (0.95 * near + 0.24 * head);

    // The head tips on the neck, not around its own middle.
    final turn = pose.roll * head;
    final px = centre.dx, py = (art.chin + art.shoulder) / 2;
    final c = math.cos(turn), s = math.sin(turn);
    final dx = x - px, dy = y - py;
    x = px + dx * c - dy * s;
    y = py + dx * s + dy * c;

    // Breathing and shrugging lift the shoulders, and hardly the head.
    final chest = 1 - head;
    y -= (pose.breath * 0.012 + pose.shrug * 0.09) * ry * chest;
    y -= pose.breath * 0.004 * ry;
    x += (x - centre.dx) * pose.breath * 0.0035 * chest;

    // The waist stays put: the higher up, the further a sway carries.
    final height = 0.35 + 0.65 * (1 - y / art.size.height).clamp(0.0, 1.0);
    x += pose.swayX * face.width * height * 1.4;
    y += pose.swayY * face.height;
    final scale = 1 + pose.lean * 0.045;
    x = centre.dx + (x - centre.dx) * scale;
    y = art.size.height + (y - art.size.height) * scale;
    return Offset(x, y);
  }

  /// The mouth as a mix of the sheet's photographs: `index → share`.
  static Map<int, double> mouthMix(PersonPose pose) {
    final happy = pose.happy.clamp(0.0, 1.0), sad = pose.sad.clamp(0.0, 1.0);
    final total = math.max(1.0, happy + sad);
    final moods = [1 - (happy + sad) / total, happy / total, sad / total];
    final round = pose.round.clamp(0.0, 1.0);
    final wide = pose.wide.clamp(0.0, 1.0) * (1 - round);
    final shapes = [round, 1 - round - wide, wide];
    final jaw = pose.jaw.clamp(0.0, 1.0) * (mouthSteps - 1);
    final step = math.min(jaw.floor(), mouthSteps - 2);
    final mix = <int, double>{};
    for (var m = 0; m < moods.length; m++) {
      for (var s = 0; s < shapes.length; s++) {
        for (var o = 0; o < 2; o++) {
          final share = moods[m] * shapes[s] * (o == 0 ? 1 - (jaw - step) : jaw - step);
          if (share > 0.02) {
            mix[(m * mouthShapes.length + s) * mouthSteps + step + o] = share;
          }
        }
      }
    }
    return mix;
  }

  /// Brows and lids, then how far the eyes have left the middle.
  static Map<int, double> eyeMix(PersonPose pose) {
    final raw = [
      0.0,
      pose.squint.clamp(0.0, 1.0),
      pose.worried.clamp(0.0, 1.0),
      pose.raised.clamp(0.0, 1.0),
      pose.cross.clamp(0.0, 1.0),
    ];
    final sum = raw.fold<double>(0, (a, b) => a + b);
    final total = math.max(1.0, sum);
    raw[0] = total - sum;
    final lids = pose.lids.clamp(0.0, 1.0) * (lidSteps - 1);
    final step = math.min(lids.floor(), lidSteps - 2);
    final away = math.min(1.0, math.max(pose.lookX.abs(), pose.lookY.abs())) *
        (1 - pose.lids.clamp(0.0, 1.0));
    final mix = <int, double>{};
    for (var m = 0; m < raw.length; m++) {
      for (var l = 0; l < 2; l++) {
        final share = raw[m] / total * (l == 0 ? 1 - (lids - step) : lids - step) *
            (1 - away);
        if (share > 0.02) mix[m * lidSteps + step + l] = share;
      }
    }
    final across = pose.lookX.abs() + pose.lookY.abs();
    if (away > 0.02 && across > 0) {
      const first = 5 * lidSteps;
      final x = away * pose.lookX.abs() / across;
      final y = away * pose.lookY.abs() / across;
      if (x > 0.02) mix[first + (pose.lookX > 0 ? 1 : 0)] = x;
      if (y > 0.02) mix[first + (pose.lookY < 0 ? 2 : 3)] = y;
    }
    return mix;
  }

  void paint(Canvas canvas, Size size, PersonPose pose, double time) {
    final whole = art.size;
    // Fill the screen, a little larger, so a sway never shows an edge.
    final cover = math.max(size.width / whole.width, size.height / whole.height);
    final zoom = cover * 1.06;
    // The face sits a little above the middle, like on a real call.
    final faceY = art.face.center.dy * zoom;
    final slack = whole.height * zoom - size.height;
    final top = -(faceY - size.height * 0.42).clamp(slack * 0.12, slack * 0.88);
    final left = size.width / 2 - art.face.center.dx * zoom;
    final least = size.width - whole.width * zoom;

    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..translate(least < 0 ? left.clamp(least * 0.94, least * 0.06) : least / 2, top)
      ..scale(zoom);

    // A phone or laptop is never perfectly steady, and the room behind moves
    // less than the person in front of it.
    final jitterX = math.sin(time * 0.37) * 1.1, jitterY = math.sin(time * 0.29) * 0.9;
    final smooth = Paint()..filterQuality = FilterQuality.medium;
    final room = (Offset.zero & whole)
        .inflate(whole.width * 0.02)
        .shift(Offset(jitterX * 0.5 - pose.swayX * art.face.width * 0.06, jitterY * 0.5));
    canvas.drawImageRect(
      art.scene,
      Offset.zero & Size(art.scene.width.toDouble(), art.scene.height.toDouble()),
      room,
      smooth,
    );
    canvas.translate(jitterX, jitterY);

    Offset at(Offset p) => place(p, pose);
    _body.draw(canvas, at, _bodyTexture,
        Offset.zero & Size(art.person.width.toDouble(), art.person.height.toDouble()), 1);
    _blend(canvas, _eyes, art.eyes, _eyeTexture, eyeMix(pose), at);
    _blend(canvas, _mouth, art.mouth, _mouthTexture, mouthMix(pose), at);
    canvas.restore();
  }

  /// Morphs between pictures: every point goes to where the mix as a whole
  /// puts it, each picture is stretched to agree, and only then are they laid
  /// over each other, so that each ends up with exactly its share.
  void _blend(Canvas canvas, _Mesh mesh, PatchSheet sheet, Shader texture,
      Map<int, double> mix, Offset Function(Offset) at) {
    final parts = mix.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    if (parts.isEmpty) return;
    final whole = parts.fold<double>(0, (sum, p) => sum + p.value);
    final sx = sheet.rect.width / sheet.cell.width;
    final sy = sheet.rect.height / sheet.cell.height;
    mesh.bend(at, (point) {
      var x = 0.0, y = 0.0;
      for (final part in parts) {
        x += sheet.moveX(part.key, point) * part.value;
        y += sheet.moveY(part.key, point) * part.value;
      }
      return Offset(x / whole * sx, y / whole * sy);
    });
    var sum = 0.0;
    for (final part in parts) {
      sum += part.value;
      mesh.lay(canvas, texture, sheet.source(part.key), part.value / sum,
          (point) => Offset(
              sheet.moveX(part.key, point), sheet.moveY(part.key, point)));
    }
  }

  void dispose() {
    _bodyTexture.dispose();
    _mouthTexture.dispose();
    _eyeTexture.dispose();
  }
}

/// A grid of triangles over part of the photograph.
class _Mesh {
  _Mesh(this.rect, this.columns, this.rows)
      : _positions = Float32List((columns + 1) * (rows + 1) * 2),
        _coordinates = Float32List((columns + 1) * (rows + 1) * 2),
        _indices = Uint16List(columns * rows * 6) {
    var i = 0;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < columns; c++) {
        final a = r * (columns + 1) + c, b = a + columns + 1;
        _indices.setAll(i, [a, a + 1, b, a + 1, b + 1, b]);
        i += 6;
      }
    }
  }

  final Rect rect;
  final int columns, rows;
  final Float32List _positions, _coordinates;
  final Uint16List _indices;

  static Offset _still(int point) => Offset.zero;

  /// Puts the grid where [at] says, after shifting each point by [move].
  void bend(Offset Function(Offset) at,
      [Offset Function(int point) move = _still]) {
    var i = 0;
    for (var r = 0; r <= rows; r++) {
      for (var c = 0; c <= columns; c++) {
        final p = at(Offset(rect.left + rect.width * c / columns,
                rect.top + rect.height * r / rows) +
            move(i >> 1));
        _positions[i++] = p.dx;
        _positions[i++] = p.dy;
      }
    }
  }

  void lay(Canvas canvas, Shader texture, Rect source, double opacity,
      [Offset Function(int point) move = _still]) {
    // Half a pixel in, or the neighbouring picture shines through.
    final from = source.deflate(0.5);
    var i = 0;
    for (var r = 0; r <= rows; r++) {
      for (var c = 0; c <= columns; c++) {
        final moved = move(i >> 1);
        _coordinates[i++] = (from.left + from.width * c / columns + moved.dx)
            .clamp(from.left, from.right);
        _coordinates[i++] = (from.top + from.height * r / rows + moved.dy)
            .clamp(from.top, from.bottom);
      }
    }
    final vertices = Vertices.raw(VertexMode.triangles, _positions,
        textureCoordinates: _coordinates, indices: _indices);
    canvas.drawVertices(
      vertices,
      BlendMode.srcOver,
      Paint()
        ..shader = texture
        ..color = Color.fromRGBO(255, 255, 255, opacity.clamp(0.0, 1.0)),
    );
    vertices.dispose();
  }

  void draw(Canvas canvas, Offset Function(Offset) at, Shader texture,
      Rect source, double opacity) {
    bend(at);
    lay(canvas, texture, source, opacity);
  }
}
