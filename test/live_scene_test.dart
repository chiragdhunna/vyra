import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyra/features/live/engine/activity.dart';
import 'package:vyra/features/live/engine/scene_director.dart';
import 'package:vyra/features/live/models/character.dart';
import 'package:vyra/features/live/widgets/live_scene.dart';
import 'package:vyra/services/voice/lip_sync.dart';
import 'package:vyra/services/voice/tts_service.dart';

void main() {
  group('LipSync', () {
    late DateTime now;
    late LipSync lips;
    void wait(int ms) => now = now.add(Duration(milliseconds: ms));

    setUp(() {
      now = DateTime(2026);
      lips = LipSync(clock: () => now);
    });

    test('is closed until a line begins and after it ends', () {
      expect(lips.shape.open, 0);
      lips.begin('ah');
      wait(20);
      expect(lips.shape.open, greaterThan(0.8));
      wait(5000);
      expect(lips.shape.open, 0);
      lips.begin('ah');
      lips.end();
      expect(lips.shape.open, 0);
    });

    test('different sounds make different mouths', () {
      MouthShape at(String sound) {
        lips.begin(sound);
        wait(10);
        return lips.shape;
      }

      expect(at('mmm').open, 0);
      expect(at('oo').round, greaterThan(0.8));
      expect(at('ee').width, greaterThan(0.8));
      expect(at('aa').open, greaterThan(at('ee').open));
    });

    test('a word report pulls the mouth back to the voice', () {
      const line = 'mmmmmmmmmm oo';
      lips.begin(line);
      wait(100); // the estimate says we are still humming
      expect(lips.shape.round, lessThan(0.1));
      lips.onWord(line.indexOf('oo'));
      wait(10);
      expect(lips.shape.round, greaterThan(0.8));
    });

    test('timed words follow the audio, and the player position wins', () {
      const line = 'mm oo';
      lips.beginTimed(line, [
        [500, 0],
        [1500, 3],
      ]);
      wait(100);
      expect(lips.shape.open, 0);
      wait(1410);
      expect(lips.shape.round, greaterThan(0.8));
      lips.syncTo(520); // playback was late
      expect(lips.shape.round, lessThan(0.1));
    });

    test('odd input never throws', () {
      for (final text in ['', '...', '123', 'नमस्ते', '🙂 hi']) {
        lips.begin(text);
        lips.onWord(999);
        lips.beginTimed(text, [
          [0, 0],
          [10, 400],
        ]);
        wait(50);
        expect(lips.shape.open, inInclusiveRange(0, 1));
      }
    });
  });

  group('SceneDirector', () {
    const idle = SceneInput();
    const talking =
        SceneInput(speaking: true, mouth: MouthShape(0.9, 0.2), emotion: 'happy');

    void run(SceneDirector d, double seconds, SceneInput input) {
      for (var t = 0.0; t < seconds; t += 1 / 20) {
        d.update(1 / 20, input);
      }
    }

    test('everyone wanders between several activities unprompted', () {
      for (final character in Character.all) {
        final seen = <Activity>{};
        final d = SceneDirector(character,
            random: math.Random(5), onActivity: seen.add);
        run(d, 600, idle);
        expect(seen.length, greaterThanOrEqualTo(4), reason: character.id);
        expect(character.likes.keys, containsAll(seen));
      }
    });

    test('they walk to where the activity happens', () {
      final d = SceneDirector(Character.kaito, random: math.Random(1))
        ..start(Activity.cook);
      expect(d.settled, isFalse);
      run(d, 6, idle);
      expect(d.settled, isTrue);
      expect(d.x, Spot.kitchen.x);
    });

    test('conversation holds them still and moves the mouth', () {
      final d = SceneDirector(Character.sora, random: math.Random(2))
        ..start(Activity.hangOut);
      run(d, 90, talking);
      expect(d.activity, Activity.hangOut);
      expect(d.attention, greaterThan(0.9));
      expect(d.face.mouthOpen, greaterThan(0.6));
      run(d, 1, idle);
      expect(d.face.mouthOpen, lessThan(0.05));
    });
  });

  test('five distinct characters, with a safe fallback', () {
    expect(Character.all.map((c) => c.id).toSet(),
        {'vyra', 'kaito', 'mirei', 'sora', 'taren'});
    expect(Character.byId('nobody').id, 'vyra');
  });

  test('pickMale is not fooled by "female"', () {
    expect(TtsService.pickMale([{'name': 'English Female', 'locale': 'en-GB'}]), isNull);
    expect(
        TtsService.pickMale([
          {'name': 'en-us-x-sfg-local', 'locale': 'en-US'},
          {'name': 'en-us-x-iom-local', 'locale': 'en-US'},
        ])!['name'],
        'en-us-x-iom-local');
  });

  testWidgets('every activity paints for every character', (tester) async {
    for (final character in Character.all) {
      final key = GlobalKey<LiveSceneState>();
      await tester.pumpWidget(MaterialApp(
        home: LiveScene(
          key: key,
          character: character,
          playing: false,
          input: () => const SceneInput(speaking: true, gesture: 'wave', emotion: 'cry'),
        ),
      ));
      for (final activity in Activity.values) {
        key.currentState!.director
          ..start(activity)
          ..x = activity.spot.x
          ..walking = false;
        key.currentState!.advance(0.05);
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '${character.id} $activity');
      }
    }
  });
}
