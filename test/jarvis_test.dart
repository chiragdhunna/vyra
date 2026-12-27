// Talking over them, being seen, and asking them to do things.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:vyra/features/live/engine/activity.dart';
import 'package:vyra/features/live/engine/scene_director.dart';
import 'package:vyra/features/live/models/character.dart';
import 'package:vyra/features/live/widgets/call_overlay.dart';
import 'package:vyra/services/backend/realtime_events.dart';
import 'package:vyra/services/vision/frame_encoder.dart';
import 'package:vyra/services/voice/lip_sync.dart';

void main() {
  group('asked to dance', () {
    const talking = SceneInput(speaking: true, mouth: MouthShape(0.6, 0.2));
    void run(SceneDirector d, double seconds, SceneInput input) {
      for (var t = 0.0; t < seconds; t += 1 / 60) {
        d.update(1 / 60, input);
      }
    }

    for (final character in Character.all) {
      test('${character.name} dances on while you both talk', () {
        final d = SceneDirector(character, random: math.Random(3))
          ..start(Activity.study);
        run(d, 12, const SceneInput());
        d.perform(Activity.dance);
        run(d, 8, talking); // walks over even though they are speaking
        expect(d.walking, isFalse);
        final hands = <double>[];
        for (var i = 0; i < 40; i++) {
          run(d, 0.1, i.isEven ? talking : const SceneInput(userVoice: 0.9));
          hands.add(d.pose.handR.dy);
        }
        expect(d.activity, Activity.dance);
        expect(hands.reduce(math.max) - hands.reduce(math.min),
            greaterThan(20));
        expect(d.face.mouthOpen, greaterThanOrEqualTo(0));
      });
    }

    test('stops when told, and does not dance forever', () {
      final d = SceneDirector(Character.sora, random: math.Random(3))
        ..perform(Activity.dance);
      run(d, 5, talking);
      d.perform(null);
      expect((d.activity, d.requested), (Activity.hangOut, false));
      d.perform(Activity.dance);
      run(d, 60, talking);
      expect(d.requested, isFalse);
    });

    test('a dance of their own still stops to talk', () {
      final d = SceneDirector(Character.sora, random: math.Random(3))
        ..start(Activity.dance);
      expect(d.requested, isFalse);
    });
  });

  test('the mouth shuts while paused and carries on after', () {
    var now = DateTime(2026);
    final lips = LipSync(clock: () => now)..begin('aaaa aaaa aaaa');
    now = now.add(const Duration(milliseconds: 60));
    expect(lips.shape.open, greaterThan(0.5));
    lips.hold();
    expect(lips.shape.open, 0);
    lips.syncTo(60);
    now = now.add(const Duration(seconds: 5));
    lips.resume();
    expect(lips.shape.open, greaterThan(0.5));
  });

  test('new messages are understood', () {
    RealtimeEvent? read(Map<String, Object?> m) =>
        RealtimeEvent.decode(jsonEncode(m));
    expect(read({'type': 'tts.hold'}), isA<TtsHold>());
    expect(read({'type': 'tts.resume'}), isA<TtsResume>());
    expect(read({'type': 'vision.look'}), isA<VisionLook>());
    expect((read({'type': 'scene.do', 'activity': 'dance'}) as SceneDo).activity,
        'dance');
    expect(jsonDecode(ClientEvents.ttsState(playing: true, id: 4)),
        {'type': 'tts.state', 'playing': true, 'id': 4});
    expect(jsonDecode(ClientEvents.sessionStart())['can_hold'], isTrue);
  });

  group('camera pictures', () {
    // A sensor lies on its side: what is at the top of the world comes out at
    // one end of the long side. Mark that end white.
    RawFrame frame(int rotation, {required bool whiteAtLeft}) {
      const w = 720, h = 480;
      final bytes = Uint8List(w * h * 3 ~/ 2)
        ..fillRange(w * h, w * h * 3 ~/ 2, 128);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          bytes[y * w + x] = (x < w / 2) == whiteAtLeft ? 235 : 16;
        }
      }
      return RawFrame(
          bytes: bytes,
          width: w,
          height: h,
          rowStride: w,
          nv21: true,
          rotation: rotation);
    }

    for (final (rotation, left) in [(90, true), (270, false)]) {
      test('are turned upright from $rotation degrees', () {
        final jpeg = encodeRawFrame(frame(rotation, whiteAtLeft: left))!;
        expect(jpeg.length, lessThan(100000));
        final picture = img.decodeJpg(jpeg)!;
        expect(picture.height, greaterThan(picture.width));
        expect(picture.getPixel(picture.width ~/ 2, 20).r, greaterThan(200));
        expect(picture.getPixel(picture.width ~/ 2, picture.height - 20).r,
            lessThan(50));
      });
    }

    test('a broken frame is skipped', () {
      expect(
          encodeRawFrame(RawFrame(
              bytes: Uint8List(3),
              width: 720,
              height: 480,
              rowStride: 720,
              nv21: true,
              rotation: 0)),
          isNull);
    });
  });

  testWidgets('the call shows an eye when they can see you, never yourself',
      (tester) async {
    Future<void> show(bool sharing) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: CallOverlay(
              character: Character.vyra,
              status: 'Listening…',
              online: true,
              muted: false,
              cameraOn: true,
              captionsOn: true,
              caption: 'hi',
              captionIsUser: false,
              sharing: sharing,
              onTapScene: () {},
              onMute: () {},
              onCamera: () {},
              onCaptions: () {},
              onSend: (_) {},
              onMore: () {},
              onEnd: () {},
            ),
          ),
        ));
    await show(true);
    expect(find.byIcon(Icons.visibility_rounded), findsOneWidget);
    await show(false);
    expect(find.byIcon(Icons.visibility_rounded), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('typed messages and trouble with the camera are plain to see',
      (tester) async {
    final sent = <String>[];
    var fixed = 0, taps = 0;
    Future<void> show({bool online = true, String caption = ''}) =>
        tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: CallOverlay(
              character: Character.vyra,
              status: '',
              online: online,
              muted: false,
              cameraOn: true,
              captionsOn: false,
              caption: caption,
              captionIsUser: false,
              quiet: true,
              notice: CallNotice("Vyra can't see you", 'Let them', () => fixed++),
              onTapScene: () => taps++,
              onMute: () {},
              onCamera: () {},
              onCaptions: () {},
              onSend: sent.add,
              onMore: () {},
              onEnd: () {},
            ),
          ),
        ));
    await show();
    await tester.tap(find.text('Let them'));
    expect(fixed, 1);
    await tester.pump(const Duration(seconds: 7)); // the controls have gone
    expect(find.text("Vyra can't see you"), findsOneWidget);
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pump();
    expect(find.text("Vyra can't see you"), findsNothing);

    await tester.tapAt(const Offset(400, 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(taps, 1);
    await tester.tap(find.byTooltip('Type instead'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField), 'hello there');
    await show(online: false);
    await tester.tap(find.byTooltip('Send'));
    expect(sent, isEmpty); // it waits in the box instead of vanishing
    await show();
    await tester.tap(find.byTooltip('Send'));
    await show(caption: 'Hey you!');
    await tester.pump(const Duration(milliseconds: 300));
    expect(sent, ['hello there']);
    expect(find.text('hello there'), findsOneWidget);
    expect(find.text('Hey you!'), findsOneWidget); // though captions are off
    await tester.tapAt(const Offset(400, 200));
    await tester.pump(const Duration(milliseconds: 300));
    expect(taps, 1); // closing the keyboard does not cut them off
    expect(find.text('Hey you!'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
