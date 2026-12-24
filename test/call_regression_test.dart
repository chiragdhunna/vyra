// Runs the real call controller against a tiny backend on this machine, with
// a stand-in microphone. Covers what went wrong on a real phone.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vyra/core/config/env.dart';
import 'package:vyra/features/companion/providers/companion_provider.dart';
import 'package:vyra/features/live/engine/activity.dart';
import 'package:vyra/features/voice/providers/voice_provider.dart';
import 'package:vyra/services/backend/realtime_client.dart';
import 'package:vyra/services/storage/storage_service.dart';

/// The phone's recorder, as the plugin talks to it.
class FakeMic {
  final calls = <String>[];
  Map<Object?, Object?> config = const {};
  bool allowed = true;
  bool open = false;
  Completer<void>? holdPermission;

  void install() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('com.llfbandit.record/messages'), (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'create':
          final id = (call.arguments as Map)['recorderId'];
          for (final kind in ['events', 'eventsRecord']) {
            messenger.setMockMethodCallHandler(
                MethodChannel('com.llfbandit.record/$kind/$id'),
                (_) async => null);
          }
        case 'hasPermission':
          await holdPermission?.future;
          return allowed;
        case 'startStream':
          config = call.arguments as Map<Object?, Object?>;
          open = true;
        case 'stop' || 'dispose':
          open = false;
      }
      return null;
    });
  }
}

class FakeVoice extends StateNotifier<VoiceState> implements VoiceController {
  FakeVoice() : super(const VoiceState(sttAvailable: true));

  int listens = 0;
  void Function(String)? onFinal;
  final spoken = <String>[];

  @override
  Future<void> startListening({required void Function(String) onFinal}) async {
    listens++;
    this.onFinal = onFinal;
    state = state.copyWith(isListening: true);
  }

  @override
  Future<void> stopListening() async =>
      state = state.copyWith(isListening: false);

  @override
  Future<void> speak(String text) async => spoken.add(text);

  @override
  Future<void> stopSpeaking() async =>
      state = state.copyWith(isSpeaking: false);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeBackend {
  FakeBackend(this._server, this.stt) {
    _server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      sockets.add(socket);
      socket.listen((frame) {
        if (frame is! String) return;
        final event = jsonDecode(frame) as Map<String, dynamic>;
        events.add(event);
        if (event['type'] == 'session.start') {
          send({'type': 'session.ready', 'provider': 'p', 'model': 'm', 'stt': stt});
          send({'type': 'state', 'value': 'listening'});
        }
      });
    });
  }

  final HttpServer _server;
  final String stt;
  final sockets = <WebSocket>[];
  final events = <Map<String, dynamic>>[];

  static Future<FakeBackend> start({String stt = 'server'}) async =>
      FakeBackend(await HttpServer.bind(InternetAddress.loopbackIPv4, 0), stt);

  String get url => 'http://127.0.0.1:${_server.port}';
  void send(Map<String, Object?> event) => sockets.last.add(jsonEncode(event));
  Iterable<Map<String, dynamic>> of(String type) =>
      events.where((e) => e['type'] == type);
  Future<void> close() => _server.close(force: true);
}

Future<void> until(bool Function() check, {int seconds = 6}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (!check()) {
    if (DateTime.now().isAfter(end)) fail('timed out waiting');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Future<void> pause(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeMic mic;
  late FakeVoice voice;
  late ProviderContainer container;
  FakeBackend? backend;

  setUpAll(() async {
    final folder = await Directory.systemTemp.createTemp('vyra_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (_) async => folder.path);
    await StorageService.instance.init();
  });

  setUp(() {
    HttpOverrides.global = null; // the test binding blocks real sockets
    mic = FakeMic()..install();
    voice = FakeVoice();
    container = ProviderContainer(
        overrides: [voiceControllerProvider.overrideWith((ref) => voice)]);
  });

  tearDown(() async {
    await container.read(companionControllerProvider.notifier).stop();
    container.dispose();
    Env.backendOverride = '';
    await backend?.close();
    backend = null;
  });

  CompanionController call() =>
      container.read(companionControllerProvider.notifier);
  CompanionState now() => container.read(companionControllerProvider);

  Future<void> connect({String stt = 'server'}) async {
    backend = await FakeBackend.start(stt: stt);
    Env.backendOverride = backend!.url;
    await call().start();
    await until(() => now().phase.name == 'listening');
  }

  test('the mic opens once and stays open while they talk', () async {
    await connect();
    await until(() => mic.open);
    // The settings that used to silence it for good.
    expect(mic.config['audioInterruption'], 0);
    expect((mic.config['androidConfig'] as Map)['manageBluetooth'], false);
    for (var id = 1; id <= 3; id++) {
      backend!.send({'type': 'state', 'value': 'speaking'});
      backend!.send({
        'type': 'assistant.say', 'id': id, 'text': 'line $id',
        'emotion': 'happy', 'proactive': false,
      });
      backend!.send({'type': 'state', 'value': 'listening'});
    }
    await until(() => voice.spoken.length == 3);
    expect(mic.open, isTrue);
    expect(mic.calls.where((c) => c == 'startStream'), hasLength(1));
    expect(voice.listens, 0, reason: "the phone's own recognizer stays out");
  });

  test('mute closes the mic and unmute reopens it', () async {
    await connect();
    await until(() => mic.open);
    await call().toggleMute();
    expect(mic.open, isFalse);
    await call().toggleMute();
    await until(() => mic.open);
    await until(() => backend!.of('mic.state').length == 2);
    expect(backend!.of('mic.state').map((e) => e['muted']), [true, false]);
  });

  test('hiding the app holds the call, returning resumes it', () async {
    await connect();
    await until(() => mic.open);
    call().setForeground(false);
    await until(() => !mic.open && backend!.of('mic.state').isNotEmpty);
    backend!.send({
      'type': 'assistant.say', 'id': 9, 'text': 'hello?',
      'emotion': 'neutral', 'proactive': true,
    });
    await until(() => backend!.of('tts.state').isNotEmpty);
    expect(voice.spoken, isEmpty, reason: 'nobody talks from a pocket');
    call().setForeground(true);
    await until(() => mic.open);
  });

  test('hanging up while the mic is still opening leaves it closed', () async {
    mic.holdPermission = Completer();
    await connect();
    await until(() => mic.calls.contains('hasPermission'));
    final ended = call().stop();
    mic.holdPermission!.complete();
    await ended;
    await pause(100);
    expect(mic.open, isFalse);
  });

  test('calling again at once is not undone by the last hang-up', () async {
    await connect();
    await until(() => mic.open);
    unawaited(call().stop());
    await call().start();
    await until(() => backend!.of('session.start').length == 2);
    await pause(300);
    expect(now().online, isTrue);
    await until(() => mic.open);
  });

  test('a dropped call comes back remembering, without a second hello',
      () async {
    await connect();
    backend!.send({'type': 'user.final', 'text': 'I have an exam'});
    backend!.send({
      'type': 'assistant.say', 'id': 1, 'text': 'Good luck!',
      'emotion': 'caring', 'proactive': false,
    });
    await until(() => voice.spoken.isNotEmpty);
    await backend!.sockets.last.close();
    await until(() => backend!.of('session.start').length == 2);
    final (first, second) = (
      backend!.of('session.start').first,
      backend!.of('session.start').last,
    );
    expect([first['greet'], second['greet']], [true, false]);
    expect((second['history'] as List).map((t) => (t as Map)['content']),
        ['I have an exam', 'Good luck!']);
  });

  test('without server ears, the phone keeps reopening its own', () async {
    await connect(stt: 'client');
    await until(() => voice.listens == 1);
    expect(mic.open, isFalse);
    for (var round = 2; round <= 4; round++) {
      await pause(1250);
      await voice.stopListening(); // Android gives up after a silence
      await until(() => voice.listens == round);
    }
    voice.onFinal!('hello');
    await until(() => backend!.of('user.text').isNotEmpty);
  });

  test('a refused microphone is explained', () async {
    mic.allowed = false;
    await connect();
    await until(() => now().caption.contains('Allow the microphone'));
  });

  test('asked to dance, they dance; told to stop, they stop', () async {
    await connect();
    final asked = <Activity?>[];
    call().onPerform = asked.add;
    for (final name in ['dance', 'stop']) {
      backend!.send({'type': 'scene.do', 'activity': name});
    }
    await until(() => asked.length == 2);
    expect(asked, [Activity.dance, null]);
  });

  test('no picture leaves the phone before you agree', () async {
    await connect();
    backend!.send({
      'type': 'session.ready', 'provider': 'p', 'model': 'm', 'stt': 'server',
      'vision_frames': true, 'vision_on_demand': true,
    });
    await until(() => now().offersSight);
    backend!.send({'type': 'vision.look'});
    await pause(100);
    expect(backend!.of('vision.frame'), isEmpty);
    await call().answerSight(false);
    expect(now().offersSight, isFalse);
    expect(StorageService.instance.sightAsked, isTrue);
    expect(StorageService.instance.shareGlimpses, isFalse);
  });

  test('without a pausable voice, a hold simply stops it', () async {
    await connect();
    voice.state = voice.state.copyWith(isSpeaking: true);
    backend!.send({'type': 'tts.hold', 'id': 1});
    await until(() => !voice.state.isSpeaking);
  });

  test('hanging up while dialling never connects', () async {
    backend = await FakeBackend.start();
    final statuses = <RealtimeStatus>[];
    final client = RealtimeClient(
      onEvent: (_) {},
      onStatus: statuses.add,
      wsUrl: backend!.url.replaceFirst('http', 'ws'),
      apiKey: '',
    );
    final dialling = client.connect();
    await client.close();
    await dialling;
    await pause(150);
    expect(statuses, isNot(contains(RealtimeStatus.connected)));
    expect(backend!.of('session.start'), isEmpty);
  });
}
