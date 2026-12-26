import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../engine/activity.dart';
import '../engine/scene_director.dart';
import '../models/character.dart';
import '../painters/character_painter.dart';
import '../painters/room_painter.dart';
import '../person/person_scene.dart' show Performer;

/// A character living in their room, filmed by a gently moving camera.
///
/// Only the painter runs each frame; no widgets rebuild. [input] is polled so
/// the mouth is read at the exact moment it is drawn.
class LiveScene extends StatefulWidget {
  const LiveScene({
    super.key,
    required this.character,
    required this.input,
    this.onActivity,
    this.playing = true,
    this.portrait = false,
    this.now,
  });

  final Character character;
  final SceneInput Function() input;
  final ValueChanged<Activity>? onActivity;
  final bool playing;

  /// Keeps them centred and close, for choosing who to call.
  final bool portrait;
  final DateTime Function()? now;

  @override
  State<LiveScene> createState() => LiveSceneState();
}

class LiveSceneState extends State<LiveScene>
    with SingleTickerProviderStateMixin
    implements Performer {
  late SceneDirector director;
  late RoomPainter _room;
  late CharacterPainter _painter;
  late final Ticker _ticker;
  final _frame = ValueNotifier<int>(0);
  final camera = SceneCamera();
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    _build();
    if (widget.playing) _ticker.start();
  }

  void _build() {
    director = SceneDirector(widget.character, onActivity: widget.onActivity);
    _room = RoomPainter(widget.character, DayPart.at((widget.now ?? DateTime.now)()));
    _painter = CharacterPainter(widget.character.look);
    camera.reset(director.x, widget.portrait);
  }

  @override
  void didUpdateWidget(LiveScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.character.id != widget.character.id) {
      _room.dispose();
      _build();
    }
    if (widget.playing && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (!widget.playing && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void perform(Activity? activity) => director.perform(activity);

  void _tick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    advance(dt);
  }

  @visibleForTesting
  void advance(double dt) {
    if (widget.portrait) director.stay();
    director.update(dt, widget.input());
    camera.update(dt, director, widget.portrait);
    _frame.value++;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    _room.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _ScenePainter(this),
          isComplex: true,
          willChange: widget.playing,
        ),
      );
}

/// Frames the shot: wide while they potter about, close while you talk.
class SceneCamera {
  double x = 0, y = -420, height = 980;
  double _time = 0;

  void reset(double at, bool portrait) {
    x = at;
    y = portrait ? -520 : -430;
    height = portrait ? 760 : 940;
  }

  void update(double dt, SceneDirector d, bool portrait) {
    _time += dt;
    if (portrait) return;
    final near = Curves.easeInOut.transform(d.attention.clamp(0.0, 1.0));
    final seated = d.pose.sit * 105;
    final targetHeight = 940 - 330 * near;
    final targetY = -430 - 122 * near + seated * (0.4 + 0.6 * near);
    final k = 1 - math.exp(-2.6 * dt);
    x += (d.x - x) * (1 - math.exp(-3.4 * dt));
    y += (targetY - y) * k;
    height += (targetHeight - height) * k;
  }

  void apply(Canvas canvas, Size size) {
    final scale = size.height / height;
    final halfWidth = size.width / 2 / scale;
    // Never film past the end of the wall, even on a wide screen.
    final minX = RoomPainter.bounds.left + halfWidth;
    final maxX = RoomPainter.bounds.right - halfWidth;
    final cx = minX < maxX ? x.clamp(minX, maxX).toDouble() : (minX + maxX) / 2;
    final cy = math.min(y, RoomPainter.bounds.bottom - height / 2);
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(scale)
      ..translate(-cx + math.sin(_time * 0.31) * 3, -cy + math.sin(_time * 0.43) * 2.5);
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.scene) : super(repaint: scene._frame);

  final LiveSceneState scene;

  @override
  void paint(Canvas canvas, Size size) {
    final d = scene.director;
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawColor(scene.widget.character.room.wallShade, BlendMode.src);
    scene.camera.apply(canvas, size);
    scene._room.paintBack(canvas, d.time);
    canvas
      ..save()
      ..translate(d.x, 0);
    scene._painter.paint(canvas, d.pose, d.face, d.time);
    canvas.restore();
    scene._room.paintFront(canvas, d.activity, d.settled, d.time);
    scene._room.paintMood(canvas, d.x);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScenePainter old) => old.scene != scene;
}
