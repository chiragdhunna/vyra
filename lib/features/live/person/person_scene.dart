import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../core/utils/app_logger.dart';
import '../engine/activity.dart';
import '../engine/scene_director.dart';
import '../models/character.dart';
import '../widgets/live_scene.dart';
import 'person_art.dart';
import 'person_body.dart';
import 'person_painter.dart';

/// Whoever is on the call, in either look, can be asked to do something.
abstract interface class Performer {
  void perform(Activity? activity);
}

/// A lifelike person on the other end of the call.
///
/// Like [LiveScene], [input] is polled so the lips are read at the moment they
/// are drawn, and nothing rebuilds while they move. If the pictures cannot be
/// loaded, the drawn character steps in rather than an empty screen.
class PersonScene extends StatefulWidget {
  const PersonScene({
    super.key,
    required this.character,
    required this.input,
    this.onActivity,
    this.playing = true,
    this.portrait = false,
    this.bundle,
  });

  final Character character;
  final SceneInput Function() input;
  final ValueChanged<Activity>? onActivity;
  final bool playing;

  /// For choosing who to call: they simply sit there, looking at you.
  final bool portrait;
  final AssetBundle? bundle;

  @override
  State<PersonScene> createState() => PersonSceneState();
}

class PersonSceneState extends State<PersonScene>
    with SingleTickerProviderStateMixin
    implements Performer {
  late PersonBody body;
  PersonPainter? _painter;
  bool _failed = false;
  late final Ticker _ticker;
  final _frame = ValueNotifier<int>(0);
  final _drawn = GlobalKey<LiveSceneState>();
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
    _build();
    if (widget.playing) _ticker.start();
  }

  void _build() {
    body = PersonBody(widget.character,
        onActivity: widget.portrait ? null : widget.onActivity);
    _load(widget.character.id);
  }

  Future<void> _load(String id) async {
    try {
      final art = await PersonArt.load(id, bundle: widget.bundle);
      if (!mounted || id != widget.character.id) {
        art.dispose();
        return;
      }
      setState(() => _painter = PersonPainter(art));
    } catch (e) {
      AppLogger.w('No lifelike look for $id: $e', tag: 'Person');
      if (mounted && id == widget.character.id) setState(() => _failed = true);
    }
  }

  void _release() {
    final painter = _painter;
    _painter = null;
    painter?.dispose();
    painter?.art.dispose();
  }

  @override
  void didUpdateWidget(PersonScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.character.id != widget.character.id) {
      _release();
      _failed = false;
      _build();
    }
    if (widget.playing && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (!widget.playing && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    advance(dt);
  }

  @visibleForTesting
  void advance(double dt) {
    body.update(dt, widget.input());
    _frame.value++;
  }

  @override
  void perform(Activity? activity) {
    body.perform(activity);
    _drawn.currentState?.perform(activity);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return LiveScene(
        key: _drawn,
        character: widget.character,
        input: widget.input,
        onActivity: widget.onActivity,
        playing: widget.playing,
        portrait: widget.portrait,
      );
    }
    final painter = _painter;
    return ColoredBox(
      color: const Color(0xFF14100F),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 450),
        child: painter == null
            ? const SizedBox.expand()
            : RepaintBoundary(
                key: ObjectKey(painter),
                child: CustomPaint(
                  size: Size.infinite,
                  painter: _PersonCanvas(this, painter, _frame),
                  willChange: widget.playing,
                ),
              ),
      ),
    );
  }
}

class _PersonCanvas extends CustomPainter {
  _PersonCanvas(this.scene, this.painter, Listenable frame)
      : super(repaint: frame);

  final PersonSceneState scene;
  final PersonPainter painter;

  @override
  void paint(Canvas canvas, Size size) {
    // The old picture may still be fading out after it was let go.
    if (!identical(scene._painter, painter)) return;
    painter.paint(canvas, size, scene.body.pose, scene.body.time);
  }

  @override
  bool shouldRepaint(_PersonCanvas old) => old.painter != painter;
}
