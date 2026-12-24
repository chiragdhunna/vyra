import 'dart:math' as math;
import 'dart:ui';

import '../../../services/voice/lip_sync.dart';
import '../models/character.dart';
import 'activity.dart';
import 'pose.dart';

/// What the conversation is doing this frame.
class SceneInput {
  const SceneInput({
    this.emotion = 'neutral',
    this.gesture,
    this.speaking = false,
    this.listening = false,
    this.thinking = false,
    this.userVoice = 0,
    this.mouth = MouthShape.closed,
  });

  final String emotion;
  final String? gesture;
  final bool speaking;
  final bool listening;
  final bool thinking;
  final double userVoice; // 0..1, how loud the user is
  final MouthShape mouth;
}

/// Decides what a character does, walks them there, and poses them.
///
/// Nobody asks for any of this: when an activity runs out, the next is drawn
/// at random from what this character likes. Conversation always wins - they
/// look up, stop anything too lively, and stay put while talking.
class SceneDirector {
  SceneDirector(this.character, {math.Random? random, this.onActivity})
      : _random = random ?? math.Random() {
    x = Spot.middle.x;
    _left = 7 + _random.nextDouble() * 6;
    _nextBlink = 1.5;
  }

  final Character character;
  final void Function(Activity activity)? onActivity;
  final math.Random _random;

  Activity activity = Activity.hangOut;
  final Pose pose = Pose();
  final Face face = Face();
  double x = 0;
  double time = 0;
  bool walking = false;

  /// Doing what you asked, so conversation does not stop it.
  bool requested = false;

  /// 1 while the conversation has their attention; the camera moves in on it.
  double attention = 0;

  double _left = 0;
  double _step = 0;
  double _stride = 0;
  double _nextBlink = 0;
  double _blink = 0;
  double _glance = 0;
  double _nextGlance = 4;
  double _sinceTalk = 99;

  static const double _walkSpeed = 215;

  /// True while they are at the activity rather than on the way to it.
  bool get settled => !walking;

  /// Something they were asked for. Unlike their own whims it carries on while
  /// you talk to them. Null means stop and come back to you.
  void perform(Activity? wanted) {
    start(wanted ?? Activity.hangOut);
    requested = wanted != null;
    if (requested) _left = math.max(_left, 40);
  }

  void start(Activity next) {
    requested = false;
    activity = next;
    _left = next.minSeconds +
        _random.nextDouble() * (next.maxSeconds - next.minSeconds);
    _step = 0;
    walking = (x - next.spot.x).abs() > 4;
    onActivity?.call(next);
  }

  /// Keeps them where they are, for portraits.
  void stay() => _left = 10;

  Activity _pick() {
    final options = character.likes.entries
        .where((e) => e.key != activity)
        .toList(growable: false);
    var roll = _random.nextDouble() *
        options.fold<double>(0, (sum, e) => sum + e.value);
    for (final option in options) {
      roll -= option.value;
      if (roll <= 0) return option.key;
    }
    return options.last.key;
  }

  void update(double dt, SceneInput input) {
    dt = dt.clamp(0.0, 0.1).toDouble();
    time += dt;
    _step += dt;

    final talking = input.speaking || input.thinking || input.userVoice > 0.25;
    _sinceTalk = talking ? 0 : _sinceTalk + dt;
    final engaged = _sinceTalk < 3.5;
    attention += ((engaged ? 1.0 : 0.0) - attention) * (1 - math.exp(-2.2 * dt));

    if (!engaged || requested) {
      if (!walking || !requested) _left -= dt;
      if (_left <= 0) start(engaged ? Activity.hangOut : _pick());
    }

    final target = Pose();
    if (walking && (requested || !input.speaking)) {
      _walk(dt, target);
    } else {
      _breathe(target);
      final pause =
          walking || (engaged && activity.stopsToTalk && !requested);
      if (!pause) _act(target);
      if (engaged) {
        _converse(target, input,
            free: pause || (activity.handsFree && !requested));
      }
      if (input.gesture != null) _gesture(target, input.gesture!);
    }
    pose.follow(target, dt);
    _updateFace(dt, input, engaged);
  }

  void _walk(double dt, Pose p) {
    final distance = activity.spot.x - x;
    final direction = distance.sign;
    final move = _walkSpeed * dt;
    if (distance.abs() <= move) {
      x = activity.spot.x;
      walking = false;
      _step = 0;
      return;
    }
    x += direction * move;
    _stride += dt * 7.4;
    p
      ..walk = 1
      ..walkPhase = _stride
      ..facing = direction
      ..headTurn = direction * 0.75
      ..lean = direction * 0.045
      ..hop = (math.sin(_stride * 2) * 4).abs()
      ..handL = Offset(-66 + math.sin(_stride) * 46, -352 + math.cos(_stride * 2) * 5)
      ..handR = Offset(66 - math.sin(_stride) * 46, -352 + math.cos(_stride * 2) * 5);
  }

  void _breathe(Pose p) {
    final breath = math.sin(time * 1.7);
    p
      ..drop = breath * 1.6
      ..sway = math.sin(time * 0.55) * 5
      ..lean = math.sin(time * 0.55 + 0.6) * 0.012
      ..headTilt = math.sin(time * 0.43) * 0.035
      ..handL = Offset(-84 + math.sin(time * 0.8) * 3, -338 + breath * 2)
      ..handR = Offset(84 + math.sin(time * 0.7) * 3, -338 + breath * 2);
  }

  void _act(Pose p) {
    final t = _step;
    switch (activity) {
      case Activity.hangOut:
        final mood = (t / 6).floor() % 3;
        if (mood == 1) {
          p
            ..handL = const Offset(-34, -372)
            ..handR = const Offset(34, -372)
            ..headTilt = 0.07;
        } else if (mood == 2) {
          p
            ..handR = const Offset(58, -392)
            ..lean = -0.03
            ..headTurn = -0.25;
        }
      case Activity.cook:
        final angle = t * 3.1;
        p
          ..propR = Prop.spoon
          ..handR = Offset(34 + math.cos(angle) * 17, -432 + math.sin(angle) * 6)
          ..handL = const Offset(-62, -392)
          ..headNod = 0.6
          ..headTilt = 0.04
          ..lean = 0.02;
        if (t % 13 > 10.5) {
          // A taste, and a verdict.
          p
            ..handR = const Offset(36, -578)
            ..headNod = -0.1
            ..headTilt = -0.08;
        }
      case Activity.chop:
        final chop = math.max(0.0, math.sin(t * 9)) * (t % 7 > 5.6 ? 0 : 1);
        p
          ..propR = Prop.knife
          ..handR = Offset(38, -380 - chop * 24)
          ..handL = const Offset(-30, -372)
          ..headNod = 0.75
          ..lean = 0.02;
      case Activity.tea:
        final sip = t % 8 > 5.6;
        p
          ..propR = Prop.mug
          ..handR = sip ? const Offset(22, -572) : const Offset(44, -470)
          ..handL = sip ? const Offset(-22, -560) : const Offset(-30, -452)
          ..headNod = sip ? 0.12 : 0
          ..headTurn = sip ? 0 : -0.4;
      case Activity.study:
        final writing = t % 11 < 7.5;
        p
          ..drop = 46
          ..propR = Prop.pencil
          ..handR = writing
              ? Offset(30 + (t * 9) % 34 + math.sin(t * 17) * 3, -366)
              : const Offset(40, -548)
          ..handL = const Offset(-58, -364)
          ..headNod = writing ? 0.85 : -0.25
          ..headTilt = writing ? 0.06 : -0.09
          ..lean = 0.02;
      case Activity.laptop:
        p
          ..drop = 46
          ..handL = Offset(-34, -374 + math.max(0, math.sin(t * 15)) * -7)
          ..handR = Offset(34, -374 + math.max(0, math.sin(t * 13 + 2)) * -7)
          ..headNod = 0.4;
      case Activity.read:
        final turning = t % 9 > 8.2;
        p
          ..sit = 1
          ..held = Prop.book
          ..handL = const Offset(-50, -318)
          ..handR = turning ? const Offset(4, -350) : const Offset(50, -318)
          ..headNod = 0.6
          ..headTilt = 0.05;
      case Activity.game:
        final jolt = math.sin(t * 2.3) * math.sin(t * 0.9);
        p
          ..sit = 1
          ..held = Prop.controller
          ..lean = jolt * 0.07
          ..handL = Offset(-34 + jolt * 14, -330 + jolt * 9)
          ..handR = Offset(34 + jolt * 14, -330 - jolt * 9)
          ..headTilt = jolt * 0.09
          ..headNod = 0.18;
      case Activity.sketch:
        p
          ..sit = 1
          ..held = Prop.sketchpad
          ..propR = Prop.pencil
          ..handL = const Offset(-54, -304)
          ..handR = Offset(16 + math.sin(t * 5) * 17, -338 + math.cos(t * 3.4) * 10)
          ..headNod = t % 7 > 5.4 ? 0 : 0.6
          ..headTilt = -0.08;
      case Activity.phone:
        p
          ..propR = Prop.phone
          ..handR = Offset(30, -462 + math.max(0, math.sin(t * 2.2)) * 3)
          ..handL = const Offset(-44, -404)
          ..headNod = 0.6
          ..headTilt = 0.08;
      case Activity.water:
        p
          ..propL = Prop.wateringCan
          ..handL = Offset(-104, -420 + math.sin(t * 1.5) * 7)
          ..headTurn = -0.65
          ..headNod = 0.4
          ..lean = -0.06;
      case Activity.gaze:
        p
          ..handL = const Offset(-38, -388)
          ..handR = const Offset(38, -388)
          ..headTurn = -0.7
          ..headNod = -0.15;
      case Activity.stretch:
        final phase = t % 10;
        if (phase < 5) {
          final side = math.sin(t * 1.25) * 0.17;
          p
            ..lean = side
            ..handL = Offset(-64 + side * 440, -772)
            ..handR = Offset(64 + side * 440, -772)
            ..headTilt = side * 0.4;
        } else {
          final reach = math.sin(t * 2);
          p
            ..handL = Offset(-196, -552 + reach * 26)
            ..handR = Offset(196, -552 - reach * 26)
            ..spreadL = 1
            ..spreadR = 1
            ..lean = reach * 0.05
            ..footSpread = 26;
        }
      case Activity.dance:
        final beat = t * 5.6;
        final swing = math.sin(beat / 2);
        // A new move every eight beats or so.
        final move = (t / 4.5).floor() % 4;
        final up = move.isOdd;
        p
          ..drop = 12 + math.sin(beat).abs() * -12
          ..sway = swing * 30
          ..lean = swing * -0.09
          ..hop = math.max(0, math.sin(beat)) * 9
          ..headTilt = swing * 0.13
          ..footSpread = 18
          ..handL = up
              ? Offset(-156 + swing * 26, -680 + math.sin(beat) * 18)
              : Offset(-104, -470 + swing * 44)
          ..handR = up
              ? Offset(156 + swing * 26, -680 - math.sin(beat) * 18)
              : Offset(104, -470 - swing * 44)
          ..spreadL = 1
          ..spreadR = 1;
        if (move == 2) {
          // Rolling the hands in front while stepping side to side.
          p
            ..sway = swing * 46
            ..handL = Offset(-20 + math.cos(beat * 1.5) * 34,
                -470 + math.sin(beat * 1.5) * 34)
            ..handR = Offset(20 - math.cos(beat * 1.5) * 34,
                -470 - math.sin(beat * 1.5) * 34)
            ..spreadL = 0
            ..spreadR = 0;
        } else if (move == 3) {
          // One arm up, one on the hip, swapping with the music.
          final right = math.sin(beat / 4) > 0;
          const hip = Offset(70, -372);
          final high = Offset(120, -720 + math.sin(beat) * 24);
          p
            ..handR = right ? high : hip
            ..handL = right
                ? Offset(-hip.dx, hip.dy)
                : Offset(-high.dx, high.dy)
            ..spreadR = right ? 1 : 0
            ..spreadL = right ? 0 : 1;
        }
      case Activity.train:
        final phase = t % 6;
        final strike = phase < 3
            ? math.pow(math.max(0, math.sin(t * 3.6)), 3).toDouble()
            : 0.0;
        final flow = math.sin(t * 1.6);
        p
          ..footSpread = 44
          ..drop = 34
          ..headTurn = phase < 3 ? 0.35 : -0.2 * flow
          ..lean = strike * 0.07
          ..propL = Prop.lantern
          ..handL = phase < 3
              ? const Offset(-74, -500)
              : Offset(-110 + flow * 70, -560 + flow * 40)
          ..handR = phase < 3
              ? Offset(54 + strike * 132, -508 - strike * 26)
              : Offset(110 + flow * 40, -500 - flow * 70);
      case Activity.nap:
        p
          ..sit = 1
          ..drop = math.sin(time * 1.1) * 3
          ..handL = const Offset(-26, -262)
          ..handR = const Offset(26, -262)
          ..headTilt = 0.24
          ..headNod = 0.5;
    }
  }

  void _converse(Pose p, SceneInput input, {required bool free}) {
    // Faces come up to meet yours, whatever the hands are busy with.
    p
      ..headTurn = p.headTurn * 0.15
      ..headNod = p.headNod * 0.25;
    if (input.speaking) {
      final beat = math.sin(time * 2.6);
      p
        ..headTilt += math.sin(time * 1.9) * 0.05
        ..headNod += math.sin(time * 5.2) * 0.12 * (0.4 + input.mouth.open)
        ..lean += math.sin(time * 1.3) * 0.015;
      if (free) {
        // Alternate hands, with rests, so it never becomes a loop.
        final turn = (time / 2.4).floor() % 4;
        if (turn == 0 || turn == 2) {
          p
            ..handR = Offset(128 + beat * 12, -478 - beat * 20)
            ..spreadR = 0.8;
        }
        if (turn == 1 || turn == 2) {
          p
            ..handL = Offset(-124 + beat * 10, -470 + beat * 18)
            ..spreadL = 0.8;
        }
      }
    } else if (input.thinking) {
      p
        ..headTilt += 0.09
        ..headNod -= 0.2;
      if (free) {
        p
          ..handR = const Offset(26, -574)
          ..handL = const Offset(-6, -430);
      }
    } else {
      p
        ..headTilt += 0.05 + math.sin(time * 0.9) * 0.02
        ..headNod += math.max(0, math.sin(time * 2.1)) * 0.22;
    }
  }

  void _gesture(Pose p, String name) {
    switch (name) {
      case 'wave':
        p
          ..propR = Prop.none
          ..handR = Offset(150 + math.sin(time * 11) * 24, -668)
          ..spreadR = 1
          ..headTilt = 0.08;
      case 'laugh':
        p
          ..handR = p.held == Prop.none && p.propR == Prop.none
              ? const Offset(20, -566)
              : p.handR
          ..drop += math.sin(time * 15).abs() * 5
          ..headTilt = -0.07
          ..headNod = -0.15;
      case 'stretch' when !activity.atCounter:
        p
          ..handL = const Offset(-66, -772)
          ..handR = const Offset(66, -772)
          ..headTilt = 0.1;
      case 'lean':
        p
          ..lean += 0.05
          ..headTilt = 0.15;
    }
  }

  void _updateFace(double dt, SceneInput input, bool engaged) {
    final asleep = activity == Activity.nap && settled && !engaged;
    final target = Face.of(input.emotion);
    if (input.gesture == 'laugh') {
      target
        ..joy = 1
        ..smile = 1;
    }
    if (input.thinking) {
      target
        ..lookX = 0.45
        ..lookY = -0.6
        ..browRaise = 0.3;
    } else if (!engaged && settled) {
      _nextGlance -= dt;
      if (_nextGlance <= 0) {
        // Now and then they look up to check you are still there.
        _glance = _glance > 0 ? 0 : 1;
        _nextGlance = _glance > 0 ? 1.8 : 4 + _random.nextDouble() * 5;
      }
      if (_glance == 0) {
        target
          ..lookX = pose.headTurn * 0.6
          ..lookY = pose.headNod * 0.8;
      }
    } else if (walking) {
      target.lookX = pose.facing * 0.6;
    }
    if (activity == Activity.dance && settled && (!engaged || requested)) target.joy = 0.9;
    if (asleep) {
      target
        ..lids = 0
        ..smile = 0.15;
    }
    face.follow(target, dt);

    _nextBlink -= dt;
    if (_nextBlink <= 0) {
      _blink = 0.16;
      _nextBlink = _random.nextDouble() < 0.15 ? 0.3 : 2 + _random.nextDouble() * 3.4;
    }
    _blink = math.max(0, _blink - dt);
    face.blink = _blink > 0 ? math.sin(_blink / 0.16 * math.pi) : 0;

    final mouth = input.speaking
        ? input.mouth
        : asleep
            ? MouthShape(0.1 + math.sin(time * 1.1) * 0.05, -0.4, 0.5)
            : input.gesture == 'laugh'
                ? MouthShape(0.6 + math.sin(time * 15) * 0.2, 0.6)
                : MouthShape.closed;
    final k = 1 - math.exp(-26 * dt); // fast enough to land every syllable
    face
      ..mouthOpen += (mouth.open - face.mouthOpen) * k
      ..mouthWidth += (mouth.width - face.mouthWidth) * k
      ..mouthRound += (mouth.round - face.mouthRound) * k;
  }
}
