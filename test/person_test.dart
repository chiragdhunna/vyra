// A call that feels like a person: speech arriving in sentences, and a body
// that listens, thinks and reacts.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyra/core/config/env.dart';
import 'package:vyra/features/companion/providers/companion_provider.dart';
import 'package:vyra/features/live/engine/activity.dart';
import 'package:vyra/features/live/engine/scene_director.dart';
import 'package:vyra/features/live/models/character.dart';
import 'package:vyra/features/live/person/person_art.dart';
import 'package:vyra/features/live/person/person_body.dart';
import 'package:vyra/features/live/person/person_painter.dart';
import 'package:vyra/features/voice/providers/voice_provider.dart';
import 'package:vyra/services/audio/server_voice_player.dart';
import 'package:vyra/services/storage/storage_service.dart';
import 'package:vyra/services/vision/frame_encoder.dart';
import 'package:vyra/services/voice/lip_sync.dart';

import 'call_regression_test.dart' show FakeBackend, FakeMic, FakeVoice, until, pause;

class SilentPlayer implements ServerVoicePlayer {
  final played = <String>[];
  void Function()? _done;
  bool held = false;

  @override
  bool get isPlaying => _done != null;

  @override
  Future<bool> play(Uint8List mp3,
      {void Function()? onComplete,
      Duration longest = Duration.zero,
      bool callMode = false}) async {
    played.add(utf8.decode(mp3));
    held = false;
    _done = onComplete;
    return true;
  }

  void finish() {
    final done = _done;
    _done = null;
    done?.call();
  }

  @override
  Future<void> hold() async => held = true;
  @override
  Future<void> resume() async => held = false;
  @override
  Future<void> stop() async => finish();
  @override
  Future<void> dispose() async => _done = null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('a line in sentences', () {
    late SilentPlayer player;
    late FakeVoice phoneVoice;
    late ProviderContainer container;
    late FakeBackend backend;

    setUpAll(() async {
      final folder = await Directory.systemTemp.createTemp('vyra_person');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              (_) async => folder.path);
      await StorageService.instance.init();
    });

    setUp(() async {
      HttpOverrides.global = null;
      FakeMic().install();
      player = SilentPlayer();
      phoneVoice = FakeVoice();
      container = ProviderContainer(overrides: [
        voiceControllerProvider.overrideWith((ref) => phoneVoice),
        voicePlayerProvider.overrideWithValue((_) => player),
      ]);
      backend = await FakeBackend.start();
      Env.backendOverride = backend.url;
      await container.read(companionControllerProvider.notifier).start();
      await until(() => backend.sockets.isNotEmpty);
      await pause(50);
      backend.send({
        'type': 'session.ready', 'provider': 'p', 'model': 'm',
        'stt': 'server', 'tts': 'server',
      });
    });

    tearDown(() async {
      await container.read(companionControllerProvider.notifier).stop();
      container.dispose();
      Env.backendOverride = '';
      await backend.close();
    });

    void say(int id, String text) => backend.send({
          'type': 'assistant.say', 'id': id, 'text': text,
          'emotion': 'happy', 'proactive': false,
        });
    void audio(int id, int part, String text, {bool silent = false}) =>
        backend.send({
          'type': 'assistant.audio', 'id': id, 'part': part, 'at': 0,
          'text': text, 'words': [[0, 0]],
          'audio_b64': silent ? '' : base64Encode(utf8.encode(text)),
        });
    void more(int id, String text) => backend.send(
        {'type': 'assistant.more', 'id': id, 'text': text, 'emotion': 'happy'});
    void end(int id) => backend.send({'type': 'assistant.end', 'id': id});
    List<bool> reported() =>
        [for (final e in backend.of('tts.state')) e['playing'] as bool];

    test('plays in order and reports one line, not three', () async {
      say(1, 'One.');
      audio(1, 0, 'One.');
      await until(() => player.played.length == 1);
      more(1, 'One. Two.');
      audio(1, 1, 'Two.');
      await pause(60);
      expect(player.played, ['One.'], reason: 'one at a time');
      player.finish();
      await until(() => player.played.length == 2);
      player.finish(); // the third is late: wait for it, do not hand over
      await pause(60);
      expect(reported(), [true]);
      audio(1, 2, 'Three.');
      end(1);
      await until(() => player.played.length == 3);
      player.finish();
      await until(() => reported().length == 2);
      expect(reported(), [true, false]);
      expect(container.read(companionControllerProvider).caption, 'One. Two.');
    });

    test('the end may arrive after the last sentence was heard', () async {
      say(1, 'One.');
      audio(1, 0, 'One.');
      await until(() => player.isPlaying);
      player.finish();
      await pause(60);
      expect(reported(), [true]);
      end(1);
      await until(() => reported().length == 2);
    });

    test('paused between two sentences, the next one waits', () async {
      say(1, 'One.');
      audio(1, 0, 'One.');
      await until(() => player.isPlaying);
      backend.send({'type': 'tts.hold', 'id': 1});
      await until(() => player.held);
      player.finish(); // it ran out just as it was paused
      audio(1, 1, 'Two.');
      await pause(60);
      expect(player.played, hasLength(1));
      backend.send({'type': 'tts.resume', 'id': 1});
      await until(() => player.played.length == 2);
    });

    test('an interruption drops everything still to be said', () async {
      say(1, 'One.');
      audio(1, 0, 'One.');
      audio(1, 1, 'Two.');
      await until(() => player.isPlaying);
      backend.send({'type': 'tts.interrupt', 'id': 1});
      audio(1, 2, 'Three.'); // already on its way
      end(1);
      await pause(120);
      expect(player.played, ['One.']);
      expect(player.isPlaying, isFalse);
      say(2, 'Sure.');
      audio(2, 0, 'Sure.');
      await until(() => player.played.length == 2);
      expect(player.played.last, 'Sure.');
    });

    test('tapping to cut in stops the rest too', () async {
      say(1, 'One.');
      audio(1, 0, 'One.');
      audio(1, 1, 'Two.');
      await until(() => player.isPlaying);
      await pause(40);
      container.read(companionControllerProvider.notifier).interrupt();
      await until(() => reported().contains(false));
      await pause(60);
      expect(player.played, ['One.']);
    });

    test('a tap before they are heard does not lose the reply', () async {
      final call = container.read(companionControllerProvider.notifier);
      say(1, 'One.');
      await pause(60);
      call.cutIn(); // reaching for the keyboard, say
      audio(1, 0, 'One.');
      await until(() => player.isPlaying && reported().contains(true));
      expect(player.played, ['One.']);
      call.cutIn();
      await until(() => reported().contains(false));
    });

    test('when the neural voice fails, the phone says the rest', () async {
      say(1, 'One.');
      audio(1, 0, 'One.');
      audio(1, 1, 'Two. Three.', silent: true);
      await until(() => player.isPlaying);
      player.finish();
      await until(() => phoneVoice.spoken.isNotEmpty);
      expect(phoneVoice.spoken, ['Two. Three.']);
    });
  });

  group('body', () {
    PersonBody body([String id = 'vyra']) =>
        PersonBody(Character.byId(id), random: math.Random(4));
    void run(PersonBody b, SceneInput input, double seconds,
        [void Function(PersonPose pose)? each]) {
      for (var t = 0.0; t < seconds; t += 1 / 60) {
        b.update(1 / 60, input);
        each?.call(b.pose);
      }
    }

    test('is never frozen and never wild, whatever happens', () {
      for (final character in Character.all) {
        for (final emotion in [
          'neutral', 'happy', 'excited', 'thinking', 'sad', 'surprised',
          'caring', 'cry', 'angry', 'made-up',
        ]) {
          for (final gesture in [null, 'laugh', 'wave']) {
            final b = body(character.id);
            var travelled = 0.0, last = 0.0;
            run(
                b,
                SceneInput(
                    emotion: emotion, gesture: gesture, speaking: true,
                    mouth: const MouthShape(0.8, 0.4)),
                6, (p) {
              for (final v in [p.yaw, p.pitch, p.roll, p.swayX, p.swayY, p.jaw]) {
                expect(v.isFinite, isTrue);
              }
              expect(p.yaw.abs(), lessThan(0.3));
              expect(p.pitch.abs(), lessThan(0.3));
              expect(p.roll.abs(), lessThan(0.3));
              travelled += (p.yaw - last).abs();
              last = p.yaw;
            });
            expect(travelled, greaterThan(0.02));
          }
        }
      }
    });

    test('blinks like people do', () {
      final b = body();
      var blinks = 0, shut = false;
      run(b, const SceneInput(), 60, (p) {
        if (p.lids > 0.8 && !shut) blinks++;
        shut = p.lids > 0.8 || (shut && p.lids > 0.3);
      });
      expect(blinks, inInclusiveRange(9, 34));
    });

    test('looks at you more while listening than while talking', () {
      double away(SceneInput input) {
        final b = body();
        var frames = 0, gone = 0;
        run(b, input, 90, (p) {
          frames++;
          if (p.lookX.abs() > 0.2 || p.lookY.abs() > 0.25) gone++;
        });
        return gone / frames;
      }

      final listening = away(const SceneInput(listening: true, userVoice: 0.6));
      final talking = away(const SceneInput(speaking: true, mouth: MouthShape(0.5, 0)));
      expect(listening, lessThan(0.15));
      expect(talking, greaterThan(listening));
      expect(talking, lessThan(0.5));
    });

    test('looks away to think', () {
      final b = body();
      run(b, const SceneInput(thinking: true), 1);
      expect(b.pose.lookY, lessThan(-0.2));
      expect(b.pose.lookX.abs(), greaterThan(0.3));
    });

    test('nods when you finish a thought', () {
      var nods = 0;
      for (var seed = 0; seed < 20; seed++) {
        final b = PersonBody(Character.vyra, random: math.Random(seed));
        run(b, const SceneInput(listening: true, userVoice: 0.6), 3);
        final before = b.pose.pitch;
        var lowest = before;
        run(b, const SceneInput(listening: true), 0.9,
            (p) => lowest = math.max(lowest, p.pitch));
        if (lowest - before > 0.025) nods++;
      }
      expect(nods, greaterThan(8));
    });

    test('dances when asked, keeps at it while talking, stops when told', () {
      final told = <Activity>[];
      final b = PersonBody(Character.sora,
          random: math.Random(1), onActivity: told.add);
      b.perform(Activity.dance);
      double reach(SceneInput input) {
        var most = 0.0;
        run(b, input, 5, (p) => most = math.max(most, p.swayX.abs()));
        return most;
      }

      expect(reach(const SceneInput()), greaterThan(0.1));
      expect(
          reach(const SceneInput(speaking: true, mouth: MouthShape(0.5, 0))),
          greaterThan(0.1));
      b.perform(null);
      run(b, const SceneInput(speaking: true), 1);
      expect(reach(const SceneInput(speaking: true)), lessThan(0.12));
      expect(told, [Activity.dance, Activity.hangOut]);
    });

    test('keeps the mouth shut when silent', () {
      final b = body();
      run(b, const SceneInput(speaking: true, mouth: MouthShape(1, 0)), 0.5);
      expect(b.pose.jaw, greaterThan(0.6));
      run(b, const SceneInput(mouth: MouthShape(1, 0)), 0.5);
      expect(b.pose.jaw, lessThan(0.02));
    });
  });

  test('a still scene is not sent again, a moving one is', () {
    final random = math.Random(3);
    final room = Uint8List.fromList(List.generate(300, (_) => random.nextInt(256)));
    Uint8List noisy(int by) => Uint8List.fromList(
        [for (final v in room) (v + random.nextInt(by * 2) - by).clamp(0, 255)]);
    expect(sceneChanged(null, room), isTrue);
    expect(sceneChanged(room, noisy(9)), isFalse);
    final arm = noisy(5)..fillRange(100, 130, 255);
    expect(sceneChanged(room, arm), isTrue);
  });

  testWidgets('everyone has a complete, lifelike look', (tester) async {
    await tester.runAsync(() async {
      for (final character in Character.all) {
        final art = await PersonArt.load(character.id);
        final painter = PersonPainter(art);
        expect(art.chin, greaterThan(art.face.top));
        expect(art.shoulder, greaterThan(art.chin));
        for (final sheet in [art.mouth, art.eyes]) {
          expect((Offset.zero & art.size).contains(sheet.rect.center), isTrue);
        }
        final last = art.eyes.source(eyeMoods.length * lidSteps + 3);
        expect(last.bottom, lessThanOrEqualTo(art.eyes.image.height));
        final body = PersonBody(character, random: math.Random(1))
          ..perform(Activity.dance);
        for (final size in const [Size(360, 800), Size(800, 360), Size(1, 1)]) {
          for (var i = 0; i < 20; i++) {
            body.update(
                1 / 30,
                const SceneInput(
                    emotion: 'excited', speaking: true, mouth: MouthShape(0.7, 0.4)));
          }
          final recorder = PictureRecorder();
          painter.paint(Canvas(recorder), size, body.pose, body.time);
          recorder.endRecording().dispose();
        }
        painter.dispose();
        art.dispose();
      }
    });
  });

  group('blending', () {
    test('shares always add up and stay on the sheet', () {
      final random = math.Random(2);
      for (var i = 0; i < 3000; i++) {
        final pose = PersonPose()
          ..jaw = random.nextDouble() * 1.2
          ..round = random.nextDouble()
          ..wide = random.nextDouble()
          ..happy = random.nextDouble()
          ..sad = random.nextDouble()
          ..squint = random.nextDouble()
          ..worried = random.nextDouble()
          ..raised = random.nextDouble()
          ..cross = random.nextDouble()
          ..lids = random.nextDouble()
          ..lookX = random.nextDouble() * 2 - 1
          ..lookY = random.nextDouble() * 2 - 1;
        final mouth = PersonPainter.mouthMix(pose);
        final eyes = PersonPainter.eyeMix(pose);
        final cells = mouthMoods.length * mouthShapes.length * mouthSteps;
        expect(mouth.keys.every((k) => k >= 0 && k < cells), isTrue);
        expect(eyes.keys.every((k) => k >= 0 && k < 19), isTrue);
        expect(mouth.values.fold<double>(0, (a, b) => a + b), closeTo(1, 0.22));
        expect(eyes.values.fold<double>(0, (a, b) => a + b), closeTo(1, 0.2));
      }
    });

    test('a resting face is one photograph, and shut eyes are shut', () {
      expect(PersonPainter.mouthMix(PersonPose()), {4: 1.0});
      expect(PersonPainter.eyeMix(PersonPose()), {0: 1.0});
      expect(PersonPainter.eyeMix(PersonPose()..lids = 1), {2: 1.0});
      expect(PersonPainter.eyeMix(PersonPose()..lookX = 1), {16: 1.0});
      expect(PersonPainter.eyeMix(PersonPose()..lookY = 1), {18: 1.0});
    });
  });
}
