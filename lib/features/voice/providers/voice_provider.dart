import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/providers/settings_provider.dart';
import '../../../core/services/permission_service.dart';
import '../../../services/voice/lip_sync.dart';
import '../../../services/voice/stt_service.dart';
import '../../../services/voice/tts_service.dart';
import '../../avatar/providers/avatar_provider.dart';
import '../../live/models/character.dart';

final ttsServiceProvider = Provider<TtsService>((ref) => TtsService.instance);
final sttServiceProvider = Provider<SttService>((ref) => SttService.instance);

/// The mouth of whoever is speaking, read every frame by the live scene.
final lipSyncProvider = Provider<LipSync>((ref) => LipSync());

@immutable
class VoiceState {
  final bool sttAvailable;
  final bool isListening;
  final bool isSpeaking;
  final String partialText;

  const VoiceState({
    this.sttAvailable = false,
    this.isListening = false,
    this.isSpeaking = false,
    this.partialText = '',
  });

  VoiceState copyWith({
    bool? sttAvailable,
    bool? isListening,
    bool? isSpeaking,
    String? partialText,
  }) =>
      VoiceState(
        sttAvailable: sttAvailable ?? this.sttAvailable,
        isListening: isListening ?? this.isListening,
        isSpeaking: isSpeaking ?? this.isSpeaking,
        partialText: partialText ?? this.partialText,
      );
}

/// The bridge between Vyra's ears (STT), her voice (TTS) and her face: while
/// listening it feeds mic levels to the avatar; while speaking it drives
/// [LipSync] from the words the speech engine reports.
class VoiceController extends StateNotifier<VoiceState> {
  VoiceController(this._ref) : super(const VoiceState()) {
    _init();
  }

  final Ref _ref;
  void Function(String)? _onFinal;
  String _heard = ''; // latest recognized text this session
  bool _delivered = true; // whether _heard was already sent (or discarded)
  Timer? _speakPulse;
  String _line = ''; // what is being said, for the lips
  double _lineRate = 0.5;
  Map<String, String>? _maleVoice;
  bool _maleVoiceSearched = false;
  int _utterance = 0; // stopping must also cancel a line still being set up

  TtsService get _tts => _ref.read(ttsServiceProvider);
  LipSync get _lips => _ref.read(lipSyncProvider);
  SttService get _stt => _ref.read(sttServiceProvider);
  AvatarController get _avatar => _ref.read(avatarControllerProvider.notifier);

  Future<void> _init() async {
    await _tts.init(
      onStart: _onSpeakStart,
      onComplete: _onSpeakComplete,
      onWord: (offset) => _lips.onWord(offset),
      rate: _ref.read(settingsProvider).speechRate,
    );
    await _applyPreferredVoice();
    // Ask for the microphone through the shared queue so it never races the
    // weather feature's location request — concurrent dialogs dropped one
    // another (mic wasn't asked on first launch) and left the loser's Future
    // hanging. With mic already granted, speech_to_text won't prompt again.
    await PermissionService.instance.request(Permission.microphone);
    final available = await _stt.init(
      onStatus: (status) {
        if (status == 'done' || status == 'notListening') _endSession();
      },
      onError: (_) => _endSession(),
    );
    state = state.copyWith(sttAvailable: available);
  }

  /// Applies the saved TTS voice; on first run auto-picks a female voice
  /// (Vyra is a girl — she shouldn't sound like a robot butler) and persists
  /// the choice so Settings > Voice shows it.
  Future<void> _applyPreferredVoice() async {
    final settings = _ref.read(settingsProvider);
    if (settings.voiceName.isNotEmpty) {
      await _tts.applyVoice(settings.voiceName, settings.voiceLocale);
      return;
    }
    final voices = await _tts.englishVoices();
    final pick = TtsService.pickFemale(voices);
    if (pick != null) {
      await _tts.applyVoice(pick['name']!, pick['locale']!);
      await _ref
          .read(settingsProvider.notifier)
          .setVoice(pick['name']!, pick['locale']!);
    }
  }

  // --- Listening ---
  Future<void> toggleListen({required void Function(String) onFinal}) async {
    if (state.isListening) {
      await stopListening();
    } else {
      await startListening(onFinal: onFinal);
    }
  }

  Future<void> startListening({required void Function(String) onFinal}) async {
    if (!state.sttAvailable || state.isListening) return;
    await _tts.stop();
    _onFinal = onFinal;
    _heard = '';
    _delivered = false;
    state = state.copyWith(isListening: true, partialText: '');
    _avatar.setActivity(AvatarActivity.listening);
    await _stt.listen(
      onPartial: (txt) {
        _heard = txt;
        state = state.copyWith(partialText: txt);
      },
      onFinal: (txt) {
        if (txt.trim().isNotEmpty) _heard = txt;
        _deliverHeard();
        _finishListening();
      },
      onLevel: (level) =>
          _avatar.setAmplitude((level.abs() / 10).clamp(0.05, 1.0).toDouble()),
    );
  }

  Future<void> stopListening() async {
    // Explicit stop (mute, or before speaking): discard any in-progress partial.
    _delivered = true;
    await _stt.stop();
    _finishListening();
  }

  void _finishListening() {
    if (!state.isListening) return;
    state = state.copyWith(isListening: false, partialText: '');
    _avatar.idle();
  }

  // If a listen session ends without a FINAL result (common on Android), still
  // deliver the last recognized partial so the user's speech is never dropped.
  void _endSession() {
    _deliverHeard();
    _finishListening();
  }

  void _deliverHeard() {
    if (_delivered) return;
    _delivered = true;
    final text = _heard.trim();
    if (text.isNotEmpty) _onFinal?.call(text);
  }

  // --- Speaking ---
  Future<void> speak(String text) async {
    if (!_ref.read(settingsProvider).ttsEnabled) return;
    // Stop the mic before talking so she never hears herself (key for the
    // hands-free / always-listening mode).
    final utterance = ++_utterance;
    if (state.isListening) await stopListening();
    final settings = _ref.read(settingsProvider);
    final character = Character.byId(settings.characterId);
    _line = TtsService.spoken(text);
    _lineRate =
        (settings.speechRate * character.pace).clamp(0.1, 1.0).toDouble();
    await _tts.setRate(_lineRate);
    await _tts.setPitch(settings.voicePitch * character.pitch);
    final voice = character.masculineVoice ? await _findMaleVoice() : null;
    if (voice != null) {
      await _tts.applyVoice(voice['name']!, voice['locale']!);
    } else if (settings.voiceName.isNotEmpty) {
      await _tts.applyVoice(settings.voiceName, settings.voiceLocale);
    }
    if (utterance != _utterance) return;
    if (_line.isEmpty) {
      // Nothing speakable (say, only emoji): still take and end the turn.
      state = state.copyWith(isSpeaking: true);
      _onSpeakComplete();
      return;
    }
    await _tts.speak(text);
  }

  Future<Map<String, String>?> _findMaleVoice() async {
    if (!_maleVoiceSearched) {
      _maleVoice = TtsService.pickMale(await _tts.englishVoices());
      _maleVoiceSearched = true;
    }
    return _maleVoice;
  }

  Future<void> stopSpeaking() async {
    _utterance++;
    await _tts.stop();
    _onSpeakComplete();
  }

  void _onSpeakStart() {
    state = state.copyWith(isSpeaking: true);
    _avatar.setActivity(AvatarActivity.speaking);
    _speakPulse?.cancel();
    _lips.begin(_line, rate: _lineRate);
    // The orb face only knows loudness, so give it the same mouth.
    _speakPulse = Timer.periodic(const Duration(milliseconds: 90), (_) {
      _avatar.setAmplitude(0.15 + _lips.shape.open * 0.8);
    });
  }

  void _onSpeakComplete() {
    _speakPulse?.cancel();
    _speakPulse = null;
    _lips.end();
    if (mounted) state = state.copyWith(isSpeaking: false);
    _avatar.idle();
  }

  @override
  void dispose() {
    _speakPulse?.cancel();
    super.dispose();
  }
}

final voiceControllerProvider =
    StateNotifierProvider<VoiceController, VoiceState>(
  (ref) => VoiceController(ref),
);
