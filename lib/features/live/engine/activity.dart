/// Places in the room, by their x position.
enum Spot {
  kitchen(-620),
  window(-190),
  middle(150),
  sofa(490),
  desk(930);

  const Spot(this.x);
  final double x;
}

/// What a character does with their time. [label] completes the sentence
/// "right now you are ..." and is sent to the backend, so they know it too.
enum Activity {
  hangOut(Spot.middle, 'hanging out in the middle of your room', 12, 20),
  cook(Spot.kitchen, 'stirring something on the stove', 30, 55),
  chop(Spot.kitchen, 'chopping vegetables', 20, 35),
  tea(Spot.window, 'having a warm drink by the window', 22, 40),
  study(Spot.desk, 'studying and taking notes at your desk', 35, 60),
  laptop(Spot.desk, 'working on your laptop', 30, 50),
  read(Spot.sofa, 'reading a book on the sofa', 30, 55),
  game(Spot.sofa, 'playing a video game on the sofa', 28, 45),
  sketch(Spot.sofa, 'sketching in your pad', 30, 50),
  phone(Spot.middle, 'scrolling on your phone', 14, 24),
  water(Spot.window, 'watering your plants', 14, 22),
  gaze(Spot.window, 'looking out of the window', 14, 26),
  stretch(Spot.middle, 'stretching', 14, 20),
  dance(Spot.middle, 'dancing around a little', 16, 26),
  train(Spot.middle, 'practising training forms', 22, 36),
  nap(Spot.sofa, 'dozing off on the sofa', 20, 32);

  const Activity(this.spot, this.label, this.minSeconds, this.maxSeconds);

  final Spot spot;
  final String label;
  final int minSeconds;
  final int maxSeconds;

  /// Too lively (or too sleepy) to carry on with while talking to someone.
  bool get stopsToTalk => switch (this) {
        stretch || dance || train || nap => true,
        _ => false,
      };

  /// Hands are free to gesture with while speaking.
  bool get handsFree => this == hangOut || this == gaze || stopsToTalk;

  bool get atCounter => spot == Spot.kitchen || spot == Spot.desk;
}
