import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/env.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/utils/app_logger.dart';
import '../../../services/audio/call_audio.dart';
import '../../../services/audio/mic_streamer.dart';
import '../../../services/audio/server_voice_player.dart';
import '../../../services/backend/realtime_client.dart';
import '../../../services/backend/realtime_events.dart';
import '../../../services/service_providers.dart';
import '../../../services/voice/lip_sync.dart';
import '../../avatar/models/avatar_emotion.dart';
import '../../avatar/providers/avatar_provider.dart';
import '../../chat/providers/chat_provider.dart';
import '../../live/engine/activity.dart';
import '../../live/models/character.dart';
import '../../vision/providers/vision_provider.dart';
import '../../voice/providers/voice_provider.dart';

/// Makes the player for their neural voice; tests put a silent one here.
final voicePlayerProvider =
    Provider<ServerVoicePlayer Function(void Function(int ms) onPosition)>(
        (ref) => (onPosition) => ServerVoicePlayer(onPosition: onPosition));

/// How the companion is powered.
enum CompanionMode {
  /// vyra-backend with server-side ears: continuous mic streaming, true
  /// interrupt-anytime conversation (the endgame).
  backendLive,

  /// vyra-backend brain, but on-device turn-based STT (backend has no
  /// whisper installed). Still gets the backend's model + proactivity.
  backendHybrid,

  /// No backend configured: the original on-device loop (Gemini direct).
  standalone,
}

@immutable
class CompanionState {
  final CompanionMode mode;
  final CompanionPhase phase;
  final RealtimeStatus connection;
  final String brainLabel; // e.g. "ollama · llama3.1", "Gemini (on-device key)"
  final String caption; // last spoken line (hers) shown under the avatar
  final bool micMuted;
  final bool captionIsUser;

  /// The brain can look through the camera, and nobody has been asked yet.
  final bool offersSight;

  /// Pictures stay on the user's own PC.
  final bool sightIsLocal;

  /// The brain is able to look, whether or not it is allowed to.
  final bool canLook;

  const CompanionState({
    this.mode = CompanionMode.standalone,
    this.phase = CompanionPhase.connecting,
    this.connection = RealtimeStatus.disconnected,
    this.brainLabel = '',
    this.caption = '',
    this.micMuted = false,
    this.captionIsUser = false,
    this.offersSight = false,
    this.sightIsLocal = false,
    this.canLook = false,
  });

  bool get backendMode => mode != CompanionMode.standalone;
  bool get online =>
      !backendMode || connection == RealtimeStatus.connected;

  CompanionState copyWith({
    CompanionMode? mode,
    CompanionPhase? phase,
    RealtimeStatus? connection,
    String? brainLabel,
    String? caption,
    bool? micMuted,
    bool captionIsUser = false,
    bool? offersSight,
    bool? sightIsLocal,
    bool? canLook,
  }) =>
      CompanionState(
        mode: mode ?? this.mode,
        phase: phase ?? this.phase,
        connection: connection ?? this.connection,
        brainLabel: brainLabel ?? this.brainLabel,
        caption: caption ?? this.caption,
        micMuted: micMuted ?? this.micMuted,
        captionIsUser:
            caption == null ? this.captionIsUser : captionIsUser,
        offersSight: offersSight ?? this.offersSight,
        sightIsLocal: sightIsLocal ?? this.sightIsLocal,
        canLook: canLook ?? this.canLook,
      );
}

/// The conductor of the companion experience. One brain, three modes:
/// it owns the realtime socket + continuous mic when a backend is
/// configured, or drives the classic turn-based loop standalone — and in
/// every mode it keeps the avatar, captions and turn-taking in sync.
class CompanionController extends StateNotifier<CompanionState> {
  CompanionController(this._ref) : super(const CompanionState());

  final Ref _ref;

  RealtimeClient? _client;
  MicStreamer? _mic;
  ServerVoicePlayer? _serverVoice;
  Timer? _tick;
  Timer? _frameTimer;
  Timer? _speakPulse;
  Timer? _audioWatchdog;
  bool _serverTts = false;
  String _pendingSayText = '';

  // A line arrives sentence by sentence and is played the same way.
  final Queue<AssistantAudio> _sentences = Queue();
  bool _lineEnded = true; // no more sentences are coming
  bool _lineHeld = false; // paused because someone may be talking
  bool _sounding = false; // a sentence is loading or playing
  bool _reportedPlaying = false;
  int? _line; // which of their lines is playing, so late news is not misread

  /// Things they were asked to do in the room, for the screen to act out.
  /// Null means stop and come back.
  void Function(Activity? activity)? onPerform;
  final math.Random _rng = math.Random();

  bool _running = false;
  bool _foreground = true;
  bool _lastPresent = false;
  bool _lastSmiling = false;
  double _lastEyesOpen = 1.0;
  bool _spokeOnce = false;
  int _nudges = 0;
  DateTime _lastInteraction = DateTime.now();
  DateTime _lastSmileReact = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastListenStart = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastListenEnd = DateTime.fromMillisecondsSinceEpoch(0);
  Duration _rearmAfter = _quickRearm;
  static const _quickRearm = Duration(milliseconds: 400);

  /// The last few turns, to remind the backend after a dropped connection.
  final List<Map<String, String>> _turns = [];

  void _remember(String role, String text) {
    _turns.add({'role': role, 'content': text});
    if (_turns.length > 16) _turns.removeAt(0);
  }

  static const _standaloneSmileLines = [
    'I love that smile!',
    'That smile makes my day!',
    'Aww, you look happy!',
  ];
  static const _standaloneOpeners = [
    "So, what's on your mind today?",
    'How are you really doing?',
    'Tell me something good that happened recently.',
    'What have you been up to lately?',
    'Got anything fun coming up?',
  ];

  Character get _character =>
      Character.byId(_ref.read(settingsProvider).characterId);
  AvatarController get _avatar => _ref.read(avatarControllerProvider.notifier);
  VoiceController get _voice => _ref.read(voiceControllerProvider.notifier);
  bool get _ttsOn => _ref.read(settingsProvider).ttsEnabled;

  // ------------------------------------------------------------------ //
  // Lifecycle (driven by the screen)
  // ------------------------------------------------------------------ //
  Future<void> start() async {
    if (_running) return;
    _running = true;
    _foreground = true;
    _lastInteraction = DateTime.now();
    _spokeOnce = false;
    _lastPresent = false;
    _nudges = 0;
    _turns.clear();
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 2), (_) => _onTick());

    if (Env.hasBackend) {
      state = state.copyWith(
        mode: CompanionMode.backendLive,
        phase: CompanionPhase.connecting,
        brainLabel: 'connecting…',
        caption: '',
      );
      late final RealtimeClient client;
      // Events from a call that has already ended must not touch the next one.
      client = RealtimeClient(
        onEvent: (event) {
          if (identical(client, _client)) _onEvent(event);
        },
        onStatus: (status) {
          if (identical(client, _client)) _onStatus(status);
        },
        history: () => List.of(_turns),
      );
      _client = client;
      await client.connect(
        userName: _ref.read(storageServiceProvider).userName,
        greet: true,
        character: _character.id,
      );
    } else {
      state = state.copyWith(
        mode: CompanionMode.standalone,
        phase: CompanionPhase.listening,
        brainLabel: _ref.read(aiEngineProvider).label,
      );
      _avatar.react(AvatarEmotion.caring);
      // Break the ice quickly, VisionScreen-style, then open the mic.
      _lastInteraction =
          DateTime.now().subtract(const Duration(seconds: 12));
    }
  }

  Future<void> stop() async {
    if (!_running) return;
    final released = _release();
    _lips.end();
    _avatar.idle();
    await Future.wait(
        [...released, _voice.stopListening(), _voice.stopSpeaking()]);
    if (!_running) await CallAudio.end(); // unless they already called again
  }

  /// Lets go of everything before waiting for any of it, so calling again
  /// straight away starts clean instead of being torn down by this hang-up.
  List<Future<void>> _release() {
    _running = false;
    _tick?.cancel();
    _frameTimer?.cancel();
    _speakPulse?.cancel();
    _dropPendingLine();
    final (voice, mic, client) = (_serverVoice, _mic, _client);
    _serverVoice = null;
    _mic = null;
    _client = null;
    return [
      if (voice != null) voice.dispose(),
      if (mic != null) mic.dispose(),
      if (client != null) client.close(),
    ];
  }

  /// Off while the app is hidden or another screen needs the mic.
  void setForeground(bool foreground) {
    if (_foreground == foreground) return;
    _foreground = foreground;
    if (!_running) return;
    if (!foreground) {
      _client?.sendMicState(muted: true); // or they would talk to nobody
      interrupt();
      _stopMic();
      _voice.stopListening();
      CallAudio.end();
      return;
    }
    _lastInteraction = DateTime.now();
    if (!state.micMuted) _client?.sendMicState(muted: false);
    _openEars();
  }

  /// Opens whichever ears this call uses, if they should be open.
  void _openEars() {
    if (state.mode == CompanionMode.backendLive) {
      _startMicIfNeeded();
    } else {
      _armDeviceListening();
    }
  }

  // ------------------------------------------------------------------ //
  // Backend events
  // ------------------------------------------------------------------ //
  void _onStatus(RealtimeStatus status) {
    if (!mounted) return;
    state = state.copyWith(
      connection: status,
      phase: status == RealtimeStatus.connected
          ? state.phase
          : CompanionPhase.offline,
      caption: status == RealtimeStatus.connected
          ? state.caption
          : "Trying to reach my brain… is the backend running on your Wi-Fi?",
    );
    if (status != RealtimeStatus.connected) _stopMic();
  }

  void _onEvent(RealtimeEvent event) {
    if (!mounted) return;
    switch (event) {
      case SessionReady(
          :final provider,
          :final model,
          :final serverStt,
          :final serverTts,
          :final visionFrames,
          :final frameIntervalSeconds,
          :final visionOnDemand,
          :final visionLocal,
        ):
        _serverTts = serverTts;
        state = state.copyWith(
          mode: serverStt
              ? CompanionMode.backendLive
              : CompanionMode.backendHybrid,
          brainLabel: '$provider · $model',
          phase: CompanionPhase.listening,
          sightIsLocal: visionLocal,
          canLook: visionFrames,
        );
        if (_activity != null) _client?.sendScene(_activity!.label);
        if (state.micMuted || !_foreground) {
          _client?.sendMicState(muted: true);
        }
        // A new session knows nothing of what the camera already saw.
        if (_lastPresent) {
          _client?.sendVision(
              present: true, smiling: _lastSmiling, eyesOpen: _lastEyesOpen);
        }
        if (serverStt) _voice.stopListening();
        _openEars();
        _frameTimer?.cancel();
        if (visionFrames) {
          if (!_ref.read(storageServiceProvider).sightAsked) {
            state = state.copyWith(offersSight: true);
          }
          if (!visionOnDemand) {
            _frameTimer = Timer.periodic(
              Duration(
                  milliseconds: (frameIntervalSeconds * 1000).round().clamp(
                      2000, 120000)),
              (_) => _captureGlimpse(ifChanged: visionLocal),
            );
          }
          _captureGlimpse();
        }
      case StateChanged(:final phase):
        state = state.copyWith(phase: phase);
        switch (phase) {
          case CompanionPhase.listening:
            _avatar.setActivity(AvatarActivity.listening);
            if (state.mode == CompanionMode.backendHybrid) {
              _armDeviceListening();
            }
          case CompanionPhase.thinking:
            _avatar.setActivity(AvatarActivity.thinking);
          case CompanionPhase.speaking:
            break; // VoiceController flips the avatar when TTS actually starts
          case CompanionPhase.idle:
            _avatar.idle();
          default:
            break;
        }
      case UserFinal(:final text):
        _remember('user', text);
        _lastInteraction = DateTime.now();
        state = state.copyWith(caption: text, captionIsUser: true);
      case AssistantSay(:final id, :final text, :final emotion, :final gesture):
        _dropPendingLine();
        _line = id;
        _lineEnded = false;
        _lastInteraction = DateTime.now();
        _spokeOnce = true;
        _remember('assistant', text);
        state = state.copyWith(caption: text);
        if (!_foreground) {
          _client?.sendTtsState(playing: false);
          break;
        }
        _avatar.react(AvatarEmotion.fromTag(emotion));
        if (gesture.isNotEmpty) {
          _avatar.playGesture(gesture,
              duration: const Duration(milliseconds: 3200));
        }
        if (!_ttsOn) {
          // Nothing will play: tell the server immediately so it doesn't
          // wait for a TTS that never starts.
          _client?.sendTtsState(playing: false);
          if (state.mode == CompanionMode.backendHybrid) {
            Future.delayed(const Duration(milliseconds: 600),
                _armDeviceListening);
          }
        } else if (_serverTts) {
          // Her neural voice is on its way over the socket; hold for it,
          // but never go mute if it doesn't arrive.
          _pendingSayText = text;
          _audioWatchdog = Timer(const Duration(seconds: 14), () {
            if (_pendingSayText.isNotEmpty) {
              final fallback = _pendingSayText;
              _dropPendingLine();
              _voice.speak(fallback);
            }
          });
        } else {
          _voice.speak(text); // isSpeaking transitions report tts.state
        }
      case AssistantMore(:final id, :final text, :final emotion):
        if (id != _line || _turns.isEmpty) break;
        if (_turns.last['role'] == 'assistant') _turns.last['content'] = text;
        state = state.copyWith(caption: text);
        if (_pendingSayText.isNotEmpty) _pendingSayText = text;
        _avatar.react(AvatarEmotion.fromTag(emotion),
            activity: _sounding ? AvatarActivity.speaking : null);
      case AssistantAudio(:final id, :final whole):
        // Interrupted, or already spoken by the phone's own voice.
        if (id != _line || _lineEnded) break;
        _audioWatchdog?.cancel();
        _sentences.add(event);
        if (whole) _lineEnded = true;
        _playNextSentence();
      case AssistantEnd(:final id):
        if (id != _line || _lineEnded) break;
        _lineEnded = true;
        if (!_sounding && _sentences.isEmpty) _finishLine();
      case TtsHold():
        _lineHeld = true;
        if (_serverVoice?.isPlaying ?? false) {
          _lips.hold();
          _serverVoice!.hold();
        } else if (!_sounding) {
          _voice.stopSpeaking(); // the phone's own voice cannot pause
        }
      case TtsResume():
        _lineHeld = false;
        _lips.resume();
        _serverVoice?.resume();
        _playNextSentence(); // if it was paused between two of them
      case SceneDo(:final activity):
        onPerform?.call(Activity.values.asNameMap()[activity]);
      case VisionLook():
        _captureGlimpse();
      case TtsInterrupt():
        _dropPendingLine();
        _speakPulse?.cancel();
        _lips.end();
        _avatar.idle();
        _voice.stopSpeaking();
        _serverVoice?.stop();
      case ServerError(:final message):
        AppLogger.w('Backend error: $message', tag: 'Companion');
      case Pong():
        break;
    }
  }

  // ------------------------------------------------------------------ //
  // Her neural voice (server TTS) + situational sight
  // ------------------------------------------------------------------ //
  LipSync get _lips => _ref.read(lipSyncProvider);

  void _dropPendingLine() {
    _audioWatchdog?.cancel();
    _pendingSayText = '';
    _sentences.clear();
    _lineEnded = true;
    _lineHeld = false;
    _sounding = false;
    _reportedPlaying = false;
  }

  /// The whole line has been heard: the floor is yours.
  void _finishLine() {
    final line = _line;
    _dropPendingLine();
    _speakPulse?.cancel();
    _lips.end();
    _client?.sendTtsState(playing: false, id: line);
    if (mounted) _avatar.idle();
  }

  void _playNextSentence() {
    if (_sounding || _lineHeld || _sentences.isEmpty) return;
    final next = _sentences.removeFirst();
    final text = next.text.isEmpty ? _pendingSayText : next.text;
    _pendingSayText = '';
    final audio = next.audio;
    if (audio == null) {
      // No neural voice for the rest of this line, so the phone says it.
      _dropPendingLine();
      _speakPulse?.cancel();
      _voice.speak(text);
      return;
    }
    _sounding = true;
    _playServerVoice(audio, text, next.words);
  }

  Future<void> _playServerVoice(
      Uint8List mp3, String text, List<List<int>> words) async {
    // Never let the phone's ears hear the character talking.
    if (_ref.read(voiceControllerProvider).isListening) {
      await _voice.stopListening();
    }
    if (!_running) return;
    _serverVoice ??=
        _ref.read(voicePlayerProvider)((ms) => _lips.syncTo(ms));
    _speakPulse?.cancel();
    final player = _serverVoice!;
    final line = _line;
    final callMode = await CallAudio.begin();
    if (!identical(player, _serverVoice) || line != _line) return;
    if (!_sounding) return;
    final ok = await player.play(mp3,
        callMode: callMode,
        longest: Duration(
            milliseconds: words.isEmpty ? 90000 : words.last[0] + 6000),
        onComplete: () {
      if (!identical(player, _serverVoice)) return; // that call is over
      if (line != _line || !_sounding) return; // cut off
      _sounding = false;
      if (_sentences.isEmpty && _lineEnded) {
        _finishLine();
      } else {
        _lips.end(); // a breath between two sentences
        _playNextSentence();
      }
    });
    if (!identical(player, _serverVoice)) return;
    if (!ok) {
      if (line != _line || !_sounding) return;
      final rest = [text, ..._sentences.map((s) => s.text)].join(' ');
      _dropPendingLine();
      await _voice.speak(rest); // the phone's own voice, rather than silence
      return;
    }
    if (!player.isPlaying || !_sounding || line != _line) return; // cut off
    if (_lineHeld) player.hold(); // they spoke up while it was loading
    if (!_reportedPlaying) {
      _reportedPlaying = true;
      _client?.sendTtsState(playing: true, id: line);
    }
    _lips.beginTimed(text, words);
    if (_lineHeld) _lips.hold();
    _speakPulse?.cancel();
    _avatar.setActivity(AvatarActivity.speaking);
    // The orb face only knows loudness, so give it the same mouth.
    _speakPulse = Timer.periodic(const Duration(milliseconds: 90), (_) {
      _avatar.setAmplitude(0.15 + _lips.shape.open * 0.8);
    });
  }

  /// Their answer to being asked. Either way, they are not asked again.
  Future<void> answerSight(bool allow) async {
    state = state.copyWith(offersSight: false);
    await _ref.read(storageServiceProvider).setSightAsked();
    await _ref.read(settingsProvider.notifier).setShareGlimpses(allow);
    if (allow && mounted) _captureGlimpse();
  }

  void _captureGlimpse({bool ifChanged = false}) {
    if (!_running ||
        !_ref.read(settingsProvider).shareGlimpses ||
        !_foreground ||
        state.micMuted ||
        state.connection != RealtimeStatus.connected) {
      return;
    }
    _ref.read(visionControllerProvider.notifier).requestFrame((jpeg) {
      // They may have hung up or changed their mind while it was made.
      if (!_running || !_ref.read(settingsProvider).shareGlimpses) return;
      _client?.sendVisionFrame(jpeg);
    }, ifChanged: ifChanged);
  }

  // ------------------------------------------------------------------ //
  // Microphone paths
  // ------------------------------------------------------------------ //
  Future<void> _startMicIfNeeded() async {
    if (state.mode != CompanionMode.backendLive ||
        state.micMuted ||
        !_foreground ||
        !_running ||
        state.connection != RealtimeStatus.connected) {
      return;
    }
    final mic = _mic ??= MicStreamer();
    if (mic.isRunning) return;
    await CallAudio.begin();
    if (!identical(mic, _mic) || state.micMuted || !_foreground) return;
    final ok = await mic.start(_onPcm);
    if (!ok && mounted && identical(mic, _mic)) {
      state = state.copyWith(
        caption: 'I can\'t hear you. Allow the microphone for this app in '
            'your phone\'s settings.',
      );
    }
  }

  Future<void> _stopMic() async {
    await _mic?.stop();
  }

  void _onPcm(Uint8List pcm) {
    _client?.sendAudio(pcm);
    // Cheap RMS so her face pulses with your voice while listening.
    // Samples are read byte-wise (little-endian int16): the `record` plugin
    // hands out views into a larger buffer whose offsetInBytes is often NOT
    // 2-byte aligned, so ByteBuffer.asInt16List would throw a RangeError.
    if (state.phase == CompanionPhase.listening && pcm.length >= 2) {
      var acc = 0.0;
      var count = 0;
      // Sample every 8th frame (16 bytes) — plenty for an animation level.
      for (var i = 0; i + 1 < pcm.length; i += 16) {
        final v = (pcm[i] | (pcm[i + 1] << 8)).toSigned(16).toDouble();
        acc += v * v;
        count++;
      }
      if (count > 0) {
        final rms = math.sqrt(acc / count) / 32768.0;
        _avatar.setAmplitude((rms * 6).clamp(0.05, 1.0).toDouble());
      }
    }
  }

  /// Turn-based device mic (hybrid + standalone modes).
  void _armDeviceListening() {
    if (!_running || !_foreground || state.micMuted) return;
    if (state.mode == CompanionMode.backendLive) return;
    if (state.mode == CompanionMode.backendHybrid &&
        (state.phase != CompanionPhase.listening ||
            state.connection != RealtimeStatus.connected)) {
      return;
    }
    final voice = _ref.read(voiceControllerProvider);
    final responding = state.mode == CompanionMode.standalone &&
        _ref.read(chatControllerProvider).isResponding;
    if (voice.isListening ||
        voice.isSpeaking ||
        responding ||
        !voice.sttAvailable) {
      return;
    }
    if (DateTime.now().difference(_lastListenEnd) < _rearmAfter) return;
    _lastListenStart = DateTime.now();
    _voice.startListening(onFinal: _onDeviceHeard);
  }

  void _onDeviceHeard(String text) {
    _nudges = 0;
    _lastInteraction = DateTime.now();
    if (state.backendMode) {
      _remember('user', text);
      state = state.copyWith(caption: text, captionIsUser: true);
      _client?.sendUserText(text);
    } else {
      _ref.read(chatControllerProvider.notifier).send(text);
    }
  }

  // ------------------------------------------------------------------ //
  // Cross-provider wiring (installed by the provider below)
  // ------------------------------------------------------------------ //
  void onVoiceChanged(VoiceState? previous, VoiceState next) {
    if (!_running) return;
    if ((previous?.isListening ?? false) && !next.isListening) {
      // Android's recognizer ends itself after every pause. Reopen it soon,
      // but back off if it keeps failing at once (no network, no service).
      _lastListenEnd = DateTime.now();
      final lasted = _lastListenEnd.difference(_lastListenStart);
      _rearmAfter = lasted > const Duration(milliseconds: 1200)
          ? _quickRearm
          : Duration(
              milliseconds:
                  (_rearmAfter.inMilliseconds * 2).clamp(400, 10000));
      Future.delayed(_rearmAfter + const Duration(milliseconds: 50), () {
        if (mounted) _armDeviceListening();
      });
    }
    final wasSpeaking = previous?.isSpeaking ?? false;
    if (state.backendMode) {
      if (!wasSpeaking && next.isSpeaking) {
        _client?.sendTtsState(playing: true);
      } else if (wasSpeaking && !next.isSpeaking) {
        _client?.sendTtsState(playing: false);
      }
    } else if (wasSpeaking && !next.isSpeaking) {
      // Standalone: her turn ended → the floor is yours again.
      _armDeviceListening();
    }
  }

  void onChatChanged(dynamic previous, dynamic next) {
    if (!_running || state.mode != CompanionMode.standalone) return;
    final msgs = _ref.read(chatControllerProvider).messages;
    for (final m in msgs.reversed) {
      if (!m.isUser) {
        _lastInteraction = DateTime.now();
        _spokeOnce = true;
        if (mounted && state.caption != m.text) {
          state = state.copyWith(caption: m.text);
        }
        // With TTS off there's no speak-complete event to reopen the mic.
        if (!_ttsOn) {
          Future.delayed(const Duration(milliseconds: 600),
              _armDeviceListening);
        }
        break;
      }
    }
  }

  void onVisionChanged(VisionState? previous, VisionState next) {
    if (!_running) return;
    final present = next.faceCount > 0;
    final smiling = next.smileProbability > 0.6;

    if (state.backendMode) {
      final eyes = next.eyesOpen;
      final eyesChanged = (eyes - _lastEyesOpen).abs() > 0.15;
      if (present != _lastPresent || smiling != _lastSmiling || eyesChanged) {
        _lastPresent = present;
        _lastSmiling = smiling;
        _lastEyesOpen = eyes;
        _client?.sendVision(
            present: present, smiling: smiling, eyesOpen: eyes);
      }
      return;
    }

    // Standalone: light canned reactions (the backend does this via LLM).
    if (present && !_lastPresent && !_spokeOnce) {
      _sayStandalone(
        _character.hello,
        AvatarEmotion.happy,
      );
    } else if (present &&
        smiling &&
        DateTime.now().difference(_lastSmileReact) >
            const Duration(seconds: 12)) {
      _lastSmileReact = DateTime.now();
      _sayStandalone(
        _standaloneSmileLines[_rng.nextInt(_standaloneSmileLines.length)],
        AvatarEmotion.excited,
      );
    }
    _lastPresent = present;
    _lastSmiling = smiling;
  }

  // ------------------------------------------------------------------ //
  // Standalone proactivity (backend modes get this server-side)
  // ------------------------------------------------------------------ //
  void _onTick() {
    if (!_running || !_foreground || state.micMuted) return;
    if (state.mode == CompanionMode.backendLive) {
      // The mic must be open for the whole call. If another app took it, or
      // the stream died quietly, take it back.
      final mic = _mic;
      if (mic != null && !mic.isAlive) {
        AppLogger.w('Mic went quiet; reopening', tag: 'Mic');
        mic.stop().then((_) => _startMicIfNeeded());
      } else if (mic == null) {
        _startMicIfNeeded();
      }
      return;
    }
    if (state.mode == CompanionMode.backendHybrid) {
      _armDeviceListening();
      return;
    }
    if (state.mode == CompanionMode.standalone) {
      final voice = _ref.read(voiceControllerProvider);
      final responding = _ref.read(chatControllerProvider).isResponding;
      if (voice.isListening || voice.isSpeaking || responding) return;
      // After three openers they wait for you, with the mic still open.
      if (_nudges < 3 &&
          DateTime.now().difference(_lastInteraction) >=
              const Duration(seconds: 15)) {
        _nudges++;
        _sayStandalone(
          _standaloneOpeners[_rng.nextInt(_standaloneOpeners.length)],
          _rng.nextBool() ? AvatarEmotion.happy : AvatarEmotion.caring,
        );
      }
      // Keep the mic armed for the user's turn between nudges.
      _armDeviceListening();
    }
  }

  void _sayStandalone(String line, AvatarEmotion emotion) {
    if (!mounted) return;
    _spokeOnce = true;
    _lastInteraction = DateTime.now();
    state = state.copyWith(caption: line);
    _avatar.react(emotion);
    _voice.speak(line);
    if (!_ttsOn) {
      Future.delayed(const Duration(milliseconds: 700), _armDeviceListening);
    }
  }

  Activity? _activity;

  /// Lets their brain know what their body is up to.
  void onActivity(Activity activity) {
    _activity = activity;
    _client?.sendScene(activity.label);
  }

  /// A typed message, for when you cannot talk out loud.
  void sendText(String text) {
    final clean = text.trim();
    if (clean.isEmpty) return;
    _onDeviceHeard(clean);
  }

  /// Tap to cut in, once they can be heard. A tap while the reply is still on
  /// its way is someone reaching for the controls, not telling them to stop.
  void cutIn() {
    if (_reportedPlaying || _ref.read(voiceControllerProvider).isSpeaking) {
      interrupt();
    }
  }

  /// Stops whatever they are saying or about to say.
  void interrupt() {
    if (_pendingSayText.isNotEmpty || _sounding || _sentences.isNotEmpty) {
      _finishLine();
    }
    if (_serverVoice?.isPlaying ?? false) _serverVoice!.stop();
    if (_ref.read(voiceControllerProvider).isSpeaking) _voice.stopSpeaking();
  }

  // ------------------------------------------------------------------ //
  // User controls
  // ------------------------------------------------------------------ //
  Future<void> toggleMute() async {
    final muted = !state.micMuted;
    state = state.copyWith(micMuted: muted);
    if (state.backendMode) {
      _client?.sendMicState(muted: muted);
      if (muted) {
        await _stopMic();
        await _voice.stopListening();
      } else if (state.mode == CompanionMode.backendLive) {
        await _startMicIfNeeded();
      } else {
        _armDeviceListening();
      }
    } else {
      if (muted) {
        await _voice.stopListening();
      } else {
        _nudges = 0;
        _lastInteraction = DateTime.now();
        _armDeviceListening();
      }
    }
  }

  @override
  void dispose() {
    _release(); // other providers may already be gone, so leave them be
    super.dispose();
  }
}

final companionControllerProvider =
    StateNotifierProvider<CompanionController, CompanionState>((ref) {
  final controller = CompanionController(ref);
  ref.listen<VoiceState>(voiceControllerProvider, controller.onVoiceChanged);
  ref.listen<VisionState>(visionControllerProvider, controller.onVisionChanged);
  ref.listen(chatControllerProvider, controller.onChatChanged);
  return controller;
});
