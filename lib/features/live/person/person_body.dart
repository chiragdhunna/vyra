import 'dart:math' as math;

import '../../../services/voice/lip_sync.dart';
import '../engine/activity.dart';
import '../engine/scene_director.dart';
import '../models/character.dart';

/// How a feeling shows: the lower face, the brows, and how the head is held.
class Feeling {
  const Feeling({
    this.happy = 0,
    this.sad = 0,
    this.squint = 0,
    this.worried = 0,
    this.raised = 0,
    this.cross = 0,
    this.pitch = 0,
    this.roll = 0,
    this.energy = 1,
  });

  final double happy, sad; // mouth
  final double squint, worried, raised, cross; // eyes and brows
  final double pitch, roll; // radians; positive pitch looks down
  final double energy; // how lively they move

  static Feeling of(String emotion) => switch (emotion) {
        'happy' => const Feeling(happy: 0.7, squint: 0.55, energy: 1.15),
        'excited' =>
          const Feeling(happy: 0.95, squint: 0.35, raised: 0.45, energy: 1.6),
        'thinking' =>
          const Feeling(sad: 0.25, raised: 0.25, cross: 0.15, energy: 0.8),
        'sad' => const Feeling(
            sad: 0.75, worried: 0.9, pitch: 0.05, roll: 0.03, energy: 0.55),
        'surprised' => const Feeling(raised: 1, pitch: -0.03, energy: 1.3),
        'caring' => const Feeling(
            happy: 0.3, worried: 0.5, roll: 0.055, pitch: 0.02, energy: 0.75),
        'cry' => const Feeling(
            sad: 0.85, worried: 1, pitch: 0.08, roll: 0.03, energy: 0.5),
        'angry' => const Feeling(sad: 0.65, cross: 1, pitch: 0.02, energy: 1.1),
        // Nobody's resting face is blank when they are pleased to see you.
        _ => const Feeling(happy: 0.16),
      };
}

/// Everything about this instant that the painter needs.
class PersonPose {
  double yaw = 0, pitch = 0, roll = 0; // radians, small
  double swayX = 0, swayY = 0; // of the whole body, in face widths
  double lean = 0; // towards the camera, 0..1
  double breath = 0; // -1..1
  double shrug = 0; // shoulders up, 0..1

  double jaw = 0; // 0..1
  double round = 0, wide = 0;
  double happy = 0, sad = 0;
  double squint = 0, worried = 0, raised = 0, cross = 0;
  double lids = 0; // 0 open .. 1 shut
  double lookX = 0, lookY = 0; // -1..1, positive is their left / down
}

/// Someone on the other end of a video call.
///
/// Real people are never still and never move at random: the head marks the
/// stressed words, the eyes leave you while they think and come back when they
/// are done, and a listener nods when you finish a thought. That is all here.
class PersonBody {
  PersonBody(this.character, {math.Random? random, this.onActivity})
      : _random = random ?? math.Random() {
    _seed = _random.nextDouble() * 100;
    _left = 25 + _random.nextDouble() * 20;
  }

  final Character character;
  final void Function(Activity activity)? onActivity;
  final math.Random _random;
  final PersonPose pose = PersonPose();

  /// What occupies them just out of frame, when nobody is talking.
  Activity activity = Activity.hangOut;
  bool requested = false;
  double time = 0;

  late final double _seed;
  late double _left;
  double _sinceTalk = 99;
  double _sinceTheirVoice = 99;
  double _theirVoiceFor = 0;
  double _talkingFor = 0;

  // Head movements that are aimed at something, on top of the drifting.
  double _aimYaw = 0, _aimPitch = 0, _aimRoll = 0, _nextAim = 0;
  double _nod = 0, _nodSize = 0; // phase left, radians
  double _beat = 0; // follows the voice, for marking stressed words
  double _loud = 0;

  double _gazeX = 0, _gazeY = 0, _nextGaze = 0;
  double _blink = 0, _nextBlink = 1.2;
  double _brow = 0;
  bool _wasSpeaking = false;

  /// Things that can be done sitting in front of a camera.
  static const _seated = {
    Activity.hangOut, Activity.phone, Activity.read, Activity.sketch,
    Activity.laptop, Activity.study, Activity.gaze, Activity.game,
    Activity.stretch, Activity.tea, Activity.dance, Activity.nap,
  };

  void perform(Activity? wanted) {
    _start(wanted ?? Activity.hangOut);
    requested = wanted != null;
    if (requested) _left = math.max(_left, 40);
  }

  void _start(Activity next) {
    requested = false;
    activity = next;
    _left = next.minSeconds +
        _random.nextDouble() * (next.maxSeconds - next.minSeconds);
    onActivity?.call(next);
  }

  Activity _pick() {
    final options = character.likes.entries
        .where((e) =>
            _seated.contains(e.key) &&
            e.key != activity &&
            // On a call nobody falls asleep or dances out of nowhere.
            e.key != Activity.nap &&
            e.key != Activity.dance)
        .toList(growable: false);
    // Mostly people on a call just sit there with you.
    if (options.isEmpty || _random.nextDouble() < 0.5) return Activity.hangOut;
    var roll = _random.nextDouble() *
        options.fold<double>(0, (sum, e) => sum + e.value);
    for (final option in options) {
      roll -= option.value;
      if (roll <= 0) return option.key;
    }
    return options.last.key;
  }

  /// Smooth wandering between -1 and 1 that never visibly repeats.
  double _drift(double speed, double offset) {
    final t = time * speed + _seed + offset;
    return (math.sin(t) + math.sin(t * 1.93 + 1.7) * 0.6 +
            math.sin(t * 0.47 + 4.1) * 0.8) /
        2.4;
  }

  static double _towards(double from, double to, double rate, double dt) =>
      from + (to - from) * (1 - math.exp(-rate * dt));

  void nod([double size = 0.05]) {
    if (_nod > 0) return;
    _nod = math.pi * (_random.nextBool() ? 2 : 4);
    _nodSize = size * (0.8 + _random.nextDouble() * 0.5);
  }

  void update(double dt, SceneInput input) {
    dt = dt.clamp(0.0, 0.1).toDouble();
    time += dt;
    final theyTalk = !input.speaking && input.userVoice > 0.22;
    _sinceTalk =
        input.speaking || input.thinking || theyTalk ? 0 : _sinceTalk + dt;
    final engaged = _sinceTalk < 5;
    final laughing = input.gesture == 'laugh';
    final feeling = Feeling.of(input.emotion);

    if (!engaged || requested) {
      _left -= dt;
      if (_left <= 0) _start(engaged ? Activity.hangOut : _pick());
    }
    final busy = requested || !engaged ? activity : Activity.hangOut;
    final dancing = busy == Activity.dance;
    final asleep = busy == Activity.nap && !engaged;

    _listen(dt, theyTalk);
    _talkingFor = input.speaking ? _talkingFor + dt : 0;
    if (_wasSpeaking && !input.speaking) {
      // Handing over: eyes back to you, often with a small lift of the brows.
      _nextGaze = 0;
      _brow = _random.nextDouble() < 0.6 ? 0.7 : 0;
    }
    _wasSpeaking = input.speaking;

    _look(dt, input, busy, engaged);
    _aim(dt, input, busy, engaged, feeling);
    _blinking(dt, asleep);

    // The voice drives the head: louder syllables push it down a little.
    _loud = _towards(_loud, input.speaking ? input.mouth.open : 0, 9, dt);
    _beat = _towards(_beat, _loud, 3.5, dt);
    final stress = (_loud - _beat) * 0.075 * feeling.energy;
    if (_nod > 0) _nod = math.max(0, _nod - dt * 9.5);
    final nodding = _nod > 0 ? math.sin(_nod).abs() * _nodSize : 0.0;

    final life = (input.speaking ? 1.5 : theyTalk ? 0.75 : 1.0) * feeling.energy;
    var yaw = _aimYaw + _drift(0.55, 0) * 0.022 * life;
    var pitch = _aimPitch + feeling.pitch + stress + nodding +
        _drift(0.7, 20) * 0.016 * life;
    var roll = _aimRoll + feeling.roll + _drift(0.43, 40) * 0.014 * life;
    var swayX = _drift(0.31, 60) * 0.05 * life;
    var swayY = _drift(0.27, 80) * 0.012;
    var lean = theyTalk ? 0.55 : input.speaking ? 0.35 + _drift(0.2, 9) * 0.3 : 0.1;
    var shrug = 0.0;

    if (laughing) {
      final shake = math.sin(time * 24);
      pitch += -0.07 + shake * 0.008;
      swayY += shake * 0.012;
      shrug = 0.5 + shake * 0.35;
      roll += 0.03;
    } else if (input.gesture == 'wave') {
      roll += 0.06 + math.sin(time * 6) * 0.02; // hello, with the head
      swayX += math.sin(time * 6) * 0.02;
    }
    if (dancing) {
      // Seat dancing: shoulders on the beat, head answering half a beat late.
      final beat = time * 2 * math.pi * 1.9;
      final phrase = (time / 4.2).floor() % 3;
      swayX += math.sin(beat / 2) * (phrase == 1 ? 0.26 : 0.17);
      swayY += math.cos(beat).abs() * -0.045;
      roll += math.sin(beat / 2 - 0.7) * (phrase == 2 ? 0.16 : 0.105);
      yaw += math.sin(beat / 4) * 0.09;
      pitch += math.sin(beat - 0.5) * 0.035;
      shrug = (0.5 + math.sin(beat) * 0.5) * (phrase == 1 ? 0.9 : 0.5);
    } else if (busy == Activity.stretch) {
      final around = time * 0.9;
      roll += math.sin(around) * 0.16;
      pitch += math.cos(around) * 0.07;
      shrug = math.max(0, math.sin(around * 0.5)) * 0.6;
    } else if (asleep) {
      pitch += 0.13 + math.sin(time * 0.9) * 0.015;
      roll += 0.1;
    }

    final soft = dancing || laughing ? 16.0 : 7.0;
    pose
      ..yaw = _towards(pose.yaw, yaw, soft, dt)
      ..pitch = _towards(pose.pitch, pitch, nodding > 0 ? 16 : soft + 3, dt)
      ..roll = _towards(pose.roll, roll, soft, dt)
      ..swayX = _towards(pose.swayX, swayX, soft, dt)
      ..swayY = _towards(pose.swayY, swayY, soft, dt)
      ..lean = _towards(pose.lean, lean, 1.1, dt)
      ..shrug = _towards(pose.shrug, shrug, 12, dt)
      // A breath in is quicker than a breath out, and talking shortens both.
      ..breath = math.sin(time * (input.speaking ? 1.9 : 1.45) +
          0.35 * math.sin(time * 1.45));

    _expression(dt, input, feeling, laughing, dancing, asleep);
  }

  void _listen(double dt, bool theyTalk) {
    if (theyTalk) {
      _theirVoiceFor += dt;
      _sinceTheirVoice = 0;
      return;
    }
    final before = _sinceTheirVoice;
    _sinceTheirVoice += dt;
    // A pause after a good stretch of talking is where a listener nods.
    if (before < 0.28 && _sinceTheirVoice >= 0.28 && _theirVoiceFor > 1.1) {
      if (_random.nextDouble() < 0.7) nod();
      _theirVoiceFor = 0;
    }
    if (_sinceTheirVoice > 1.5) _theirVoiceFor = 0;
  }

  void _look(double dt, SceneInput input, Activity busy, bool engaged) {
    _nextGaze -= dt;
    if (_nextGaze > 0) return;
    double between(double a, double b) => a + _random.nextDouble() * (b - a);
    final before = _gazeX;
    if (input.thinking) {
      // Up and to one side, searching for the words.
      _gazeX = (_random.nextBool() ? 1 : -1) * between(0.45, 0.85);
      _gazeY = between(-0.75, -0.3);
      _nextGaze = between(0.7, 1.5);
    } else if (engaged) {
      // Speakers look away far more than listeners do.
      final away = input.speaking && _talkingFor > 1.2
          ? 0.42
          : input.speaking ? 0.15 : 0.12;
      if (_random.nextDouble() < away && _gazeX.abs() < 0.2) {
        _gazeX = between(-0.7, 0.7);
        _gazeY = between(-0.35, 0.4);
        _nextGaze = between(0.35, 1.1);
      } else {
        _gazeX = between(-0.05, 0.05);
        _gazeY = between(-0.03, 0.08); // the screen sits just under the lens
        _nextGaze = between(1.0, input.speaking ? 2.4 : 3.6);
      }
    } else {
      final (double x, double y) = switch (busy) {
        Activity.phone || Activity.read || Activity.sketch ||
        Activity.study || Activity.tea =>
          (between(-0.25, 0.25), 0.95),
        Activity.laptop || Activity.game =>
          (between(-0.3, 0.3), between(0.3, 0.5)),
        Activity.gaze => (between(-0.95, -0.6), between(-0.2, 0.1)),
        _ => (between(-0.35, 0.35), between(-0.15, 0.3)),
      };
      // Every so often they glance up to see whether you are still there.
      final checking = _random.nextDouble() < 0.28;
      _gazeX = checking ? 0 : x;
      _gazeY = checking ? 0 : y;
      _nextGaze = checking ? between(0.9, 2.2) : between(1.2, 4.5);
    }
    // Eyes often blink as they jump.
    if ((_gazeX - before).abs() > 0.4 && _random.nextDouble() < 0.5) {
      _nextBlink = 0;
    }
  }

  void _aim(double dt, SceneInput input, Activity busy, bool engaged,
      Feeling feeling) {
    _nextAim -= dt;
    if (_nextAim > 0) return;
    double around(double size) => (_random.nextDouble() * 2 - 1) * size;
    if (engaged && !(requested && busy != Activity.hangOut)) {
      final size = input.speaking ? 1.0 : 0.55;
      _aimYaw = around(0.075) * size + _gazeX * 0.05;
      _aimPitch = around(0.028) * size + _gazeY * 0.03;
      _aimRoll = around(0.045) * size;
      _nextAim = input.speaking
          ? 0.7 + _random.nextDouble() * 1.6
          : 2 + _random.nextDouble() * 3;
    } else {
      // The head follows where the eyes have gone.
      _aimYaw = _gazeX * 0.14 + around(0.03);
      _aimPitch = _gazeY * 0.13 + around(0.015);
      _aimRoll = around(0.05);
      _nextAim = math.max(0.4, _nextGaze);
    }
  }

  void _blinking(double dt, bool asleep) {
    _nextBlink -= dt;
    if (_nextBlink <= 0 && _blink <= 0) {
      _blink = 1;
      _nextBlink = _random.nextDouble() < 0.12
          ? 0.32
          : 1.8 + _random.nextDouble() * 4;
    }
    // Lids drop fast and rise more slowly, about a fifth of a second in all.
    if (_blink > 0) _blink = math.max(0, _blink - dt / 0.21);
    final down = _blink > 0.65 ? (1 - _blink) / 0.35 : _blink / 0.65;
    pose.lids = asleep ? _towards(pose.lids, 1, 4, dt) : down;
  }

  void _expression(double dt, SceneInput input, Feeling f, bool laughing,
      bool dancing, bool asleep) {
    _brow = _towards(_brow, 0, 1.6, dt);
    // A wide grin cannot be held while pronouncing things.
    final talk = input.speaking ? 0.62 : 1.0;
    final happy = laughing || dancing ? 0.95 : f.happy * talk;
    pose
      ..happy = _towards(pose.happy, asleep ? 0.05 : happy, 5, dt)
      ..sad = _towards(pose.sad, f.sad * talk, 4, dt)
      ..squint = _towards(pose.squint, laughing ? 1 : f.squint, 5, dt)
      ..worried = _towards(pose.worried, f.worried, 4, dt)
      ..raised = _towards(
          pose.raised,
          math.min(1, f.raised + _brow +
              (input.speaking ? math.max(0, _loud - _beat) * 0.5 : 0)),
          8, dt)
      ..cross = _towards(pose.cross, f.cross, 5, dt)
      ..lookX = _towards(pose.lookX, _gazeX, 32, dt) // eyes jump, not glide
      ..lookY = _towards(pose.lookY, _gazeY, 32, dt);

    final mouth = input.speaking
        ? input.mouth
        : laughing
            ? MouthShape(0.45 + math.sin(time * 24) * 0.12, 0.5)
            : input.emotion == 'surprised' && _sinceTalk < 1.2
                ? const MouthShape(0.3, 0, 0.3)
                : MouthShape.closed;
    // Quick enough for every syllable, slow enough to run them together.
    pose
      ..jaw = _towards(pose.jaw, mouth.open * 0.82, 24, dt)
      ..round = _towards(pose.round, mouth.round, 20, dt)
      ..wide = _towards(pose.wide, math.max(0, mouth.width), 20, dt);
  }
}
