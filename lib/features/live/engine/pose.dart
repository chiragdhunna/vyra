import 'dart:math' as math;
import 'dart:ui';

/// Things a character can hold.
enum Prop { none, book, mug, phone, spoon, knife, pencil, wateringCan, controller, sketchpad, lantern }

double _ease(double from, double to, double k) => from + (to - from) * k;

/// Body position in room units: feet at y = 0, up is negative, and the
/// character stands about 740 units tall. "left/right" are as seen on screen.
class Pose {
  Pose();

  double lean = 0; // torso angle, radians
  double drop = 0; // hips lowered by this much
  double sway = 0; // hips shifted sideways
  double hop = 0; // whole body lifted off the floor
  double headTilt = 0;
  double headTurn = 0; // -1 looks left .. 1 looks right
  double headNod = 0; // -1 up .. 1 down
  double sit = 0; // 0 standing .. 1 seated facing us
  double walk = 0; // how much the legs are striding
  double walkPhase = 0;
  double facing = 1; // walking direction
  Offset handL = const Offset(-84, -338);
  Offset handR = const Offset(84, -338);
  double spreadL = 0; // 0 relaxed .. 1 open palm
  double spreadR = 0;
  double footSpread = 0;
  Prop propL = Prop.none;
  Prop propR = Prop.none;
  Prop held = Prop.none; // held in both hands

  /// Moves smoothly toward [target], so any change of mind looks natural.
  void follow(Pose target, double dt) {
    final slow = 1 - math.exp(-7 * dt);
    final quick = 1 - math.exp(-13 * dt);
    lean = _ease(lean, target.lean, slow);
    drop = _ease(drop, target.drop, slow);
    sway = _ease(sway, target.sway, slow);
    hop = _ease(hop, target.hop, quick);
    headTilt = _ease(headTilt, target.headTilt, slow);
    headTurn = _ease(headTurn, target.headTurn, slow);
    headNod = _ease(headNod, target.headNod, slow);
    sit = _ease(sit, target.sit, slow);
    walk = _ease(walk, target.walk, slow);
    footSpread = _ease(footSpread, target.footSpread, slow);
    handL = Offset.lerp(handL, target.handL, quick)!;
    handR = Offset.lerp(handR, target.handR, quick)!;
    spreadL = _ease(spreadL, target.spreadL, quick);
    spreadR = _ease(spreadR, target.spreadR, quick);
    walkPhase = target.walkPhase;
    facing = target.facing;
    propL = target.propL;
    propR = target.propR;
    held = target.held;
  }
}

/// Everything the face can do.
class Face {
  Face({
    this.smile = 0.25,
    this.browRaise = 0,
    this.browTilt = 0,
    this.lids = 1,
    this.joy = 0,
    this.blush = 0.35,
    this.tears = 0,
  });

  double mouthOpen = 0;
  double mouthWidth = 0;
  double mouthRound = 0;
  double smile; // -1 .. 1
  double browRaise; // -1 .. 1
  double browTilt; // negative is cross, positive is worried
  double lids; // 0 shut .. 1 open .. 1.2 startled
  double joy; // 1 = eyes closed in a happy arc
  double blush;
  double tears;
  double lookX = 0;
  double lookY = 0;
  double blink = 0;

  static Face of(String emotion) => switch (emotion) {
        'happy' => Face(smile: 0.75, browRaise: 0.25, blush: 0.6),
        'excited' =>
          Face(smile: 1, browRaise: 0.6, lids: 1.12, blush: 0.75),
        'thinking' => Face(smile: 0, browRaise: 0.35, browTilt: -0.15, lids: 0.86),
        'sad' => Face(smile: -0.5, browRaise: 0.1, browTilt: 0.75, lids: 0.76, blush: 0.2),
        'surprised' => Face(smile: 0.1, browRaise: 1, lids: 1.2),
        'caring' => Face(smile: 0.5, browRaise: 0.15, browTilt: 0.35, lids: 0.9, blush: 0.65),
        'cry' => Face(smile: -0.7, browTilt: 1, lids: 0.62, blush: 0.5, tears: 1),
        'angry' => Face(smile: -0.45, browRaise: -0.4, browTilt: -1, lids: 0.82, blush: 0.45),
        _ => Face(),
      };

  void follow(Face target, double dt) {
    final k = 1 - math.exp(-8 * dt);
    smile = _ease(smile, target.smile, k);
    browRaise = _ease(browRaise, target.browRaise, k);
    browTilt = _ease(browTilt, target.browTilt, k);
    lids = _ease(lids, target.lids, k);
    joy = _ease(joy, target.joy, k);
    blush = _ease(blush, target.blush, k);
    tears = _ease(tears, target.tears, k * 0.5);
    lookX = _ease(lookX, target.lookX, k);
    lookY = _ease(lookY, target.lookY, k);
  }
}
