import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

/// A mouth position. [open] is jaw drop, [width] runs from pursed (-1) to
/// stretched (1), [round] pushes the lips into an "oo".
class MouthShape {
  const MouthShape(this.open, this.width, [this.round = 0]);

  final double open;
  final double width;
  final double round;

  static const closed = MouthShape(0, 0);

  static MouthShape lerp(MouthShape a, MouthShape b, double t) => MouthShape(
        lerpDouble(a.open, b.open, t)!,
        lerpDouble(a.width, b.width, t)!,
        lerpDouble(a.round, b.round, t)!,
      );
}

class _Cue {
  const _Cue(this.at, this.shape, this.offset);
  final double at; // ms from the start of the line, at normal speed
  final MouthShape shape;
  final int offset; // character position in the text
}

/// Turns the words being spoken into mouth shapes.
///
/// The phone's speech engine gives no audio, but it does announce each word as
/// it starts. So the whole line is laid out as a timeline from its spelling,
/// and every word announcement snaps that timeline back to the real voice.
/// Engines that never announce words still get the estimated timeline.
class LipSync {
  LipSync({DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  final DateTime Function() _now;
  List<_Cue> _cues = const [];
  double _speed = 1; // timeline ms per real ms
  double _anchorAt = 0;
  DateTime? _anchorTime;
  bool _held = false;

  bool get active => _anchorTime != null;

  static const _a = MouthShape(1.0, 0.15);
  static const _e = MouthShape(0.55, 0.7);
  static const _i = MouthShape(0.32, 0.95);
  static const _o = MouthShape(0.75, -0.45, 0.75);
  static const _u = MouthShape(0.38, -0.8, 1.0);
  static const _lips = MouthShape(0.0, -0.1); // m b p
  static const _teeth = MouthShape(0.14, 0.25); // f v
  static const _hiss = MouthShape(0.18, 0.55); // s z t d n
  static const _tongue = MouthShape(0.34, 0.3); // l r th
  static const _back = MouthShape(0.3, 0.1); // k g h
  static const _push = MouthShape(0.28, -0.55, 0.6); // sh ch j w

  static const _pairs = <String, (MouthShape, double)>{
    'th': (_tongue, 80), 'sh': (_push, 95), 'ch': (_push, 90),
    'ph': (_teeth, 85), 'wh': (_push, 70), 'ck': (_back, 60),
    'ng': (_back, 80), 'oo': (_u, 150), 'ou': (_o, 150), 'ow': (_o, 150),
    'ee': (_i, 145), 'ea': (_i, 140), 'ai': (_e, 145), 'ay': (_e, 145),
    'oa': (_o, 150), 'oi': (_o, 150), 'au': (_a, 150), 'aw': (_a, 150),
    'er': (_tongue, 100), 'qu': (_u, 90),
  };

  static (MouthShape, double)? _single(String ch) => switch (ch) {
        'a' => (_a, 110),
        'e' => (_e, 90),
        'i' || 'y' => (_i, 90),
        'o' => (_o, 110),
        'u' => (_u, 95),
        'm' || 'b' || 'p' => (_lips, 75),
        'f' || 'v' => (_teeth, 75),
        's' || 'z' || 't' || 'd' || 'n' || 'x' || 'c' => (_hiss, 60),
        'l' || 'r' => (_tongue, 60),
        'k' || 'g' || 'h' || 'q' => (_back, 55),
        'j' || 'w' => (_push, 70),
        _ => null,
      };

  /// Lays out [text]. [rate] is the flutter_tts rate, where 0.5 is normal.
  void begin(String text, {double rate = 0.5}) {
    final lower = text.toLowerCase();
    final cues = <_Cue>[];
    var at = 0.0;
    var i = 0;
    while (i < lower.length) {
      final pair = i + 1 < lower.length ? _pairs[lower.substring(i, i + 2)] : null;
      final hit = pair ?? _single(lower[i]);
      if (hit != null) {
        // A silent final "e" should not reopen the mouth.
        final silentE = pair == null &&
            lower[i] == 'e' &&
            i > 1 &&
            (i + 1 == lower.length || !_isLetter(lower[i + 1])) &&
            _isLetter(lower[i - 2]);
        if (!silentE) {
          cues.add(_Cue(at, hit.$1, i));
          at += hit.$2;
        }
      } else {
        final pause = switch (lower[i]) {
          '.' || '!' || '?' || '…' => 340.0,
          ',' || ';' || ':' || '—' => 190.0,
          ' ' => 28.0,
          _ => 0.0,
        };
        if (pause > 100) cues.add(_Cue(at, MouthShape.closed, i));
        at += pause;
      }
      i += pair != null ? 2 : 1;
    }
    cues.add(_Cue(at, MouthShape.closed, lower.length));
    _cues = cues;
    _speed = (rate / 0.5).clamp(0.4, 2.2).toDouble();
    _held = false;
    _anchorAt = 0;
    _anchorTime = _now();
  }

  /// Lays out [text] on known timings: `[start ms, text offset]` per word, as
  /// reported by the voice that made the audio. Far tighter than guessing.
  void beginTimed(String text, List<List<int>> words) {
    begin(text);
    if (words.isEmpty || text.isEmpty) return;
    double planned(int offset) => _cues
        .firstWhere((c) => c.offset >= offset, orElse: () => _cues.last)
        .at;
    final timed = <_Cue>[const _Cue(0, MouthShape.closed, 0)];
    for (var i = 0; i < words.length; i++) {
      final start = words[i][0].toDouble();
      final from = words[i][1];
      final last = i + 1 == words.length;
      final to = last ? text.length + 1 : words[i + 1][1];
      final guess = last ? 0.0 : planned(to) - planned(from);
      // Squeeze a word to fit its slot; stretch it only a little, so a pause
      // after it stays a pause.
      final scale = guess <= 0
          ? 1.0
          : ((words[i + 1][0] - start) / guess).clamp(0.2, 1.4).toDouble();
      final base = planned(from);
      for (final cue in _cues) {
        if (cue.offset < from || cue.offset >= to) continue;
        timed.add(_Cue(start + (cue.at - base) * scale, cue.shape, cue.offset));
      }
    }
    _cues = timed;
  }

  /// The player says the audio is at [ms]; follow it.
  void syncTo(int ms) {
    if (_anchorTime == null) return;
    _anchorAt = ms.toDouble();
    _anchorTime = _now();
  }

  static bool _isLetter(String ch) =>
      ch.codeUnitAt(0) >= 97 && ch.codeUnitAt(0) <= 122;

  /// The voice just reached the word at [offset]: line the mouth up with it.
  void onWord(int offset) {
    final started = _anchorTime;
    if (started == null) return;
    final cue = _cues.firstWhere((c) => c.offset >= offset, orElse: () => _cues.last);
    final now = _now();
    final real = now.difference(started).inMicroseconds / 1000;
    final planned = cue.at - _anchorAt;
    if (real > 60 && planned > 60) {
      // Learn this voice's pace, gently, so words without news stay close.
      final measured = (planned / real).clamp(0.4, 2.5).toDouble();
      _speed = _speed * 0.6 + measured * 0.4;
    }
    _anchorAt = cue.at;
    _anchorTime = now;
  }

  /// Freezes the line with the mouth shut while the voice is paused.
  void hold() => _held = _anchorTime != null;

  void resume() {
    if (!_held) return;
    _held = false;
    _anchorTime = _now();
  }

  void end() {
    _held = false;
    _anchorTime = null;
    _cues = const [];
  }

  /// The mouth right now, blended between neighbouring sounds.
  MouthShape get shape {
    final started = _anchorTime;
    if (started == null || _held || _cues.isEmpty) return MouthShape.closed;
    final t = _anchorAt + _now().difference(started).inMicroseconds / 1000 * _speed;
    var lo = 0;
    var hi = _cues.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_cues[mid].at <= t) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    final current = _cues[lo];
    if (lo == _cues.length - 1) return current.shape;
    final next = _cues[lo + 1];
    // Lips start moving toward a sound shortly before it is heard.
    final blend = ((t - (next.at - 55)) / 55).clamp(0.0, 1.0).toDouble();
    return MouthShape.lerp(
        current.shape, next.shape, (1 - math.cos(blend * math.pi)) / 2);
  }
}
