import 'dart:async';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';

import '../../core/utils/app_logger.dart';

/// Plays a character's neural voice — MP3 utterances synthesized on the backend
/// (Edge neural TTS) and shipped over the websocket. This is what replaces
/// the robotic device engine: a genuinely natural voice.
///
/// One utterance at a time; [stop] cuts speech instantly (barge-in).
class ServerVoicePlayer {
  ServerVoicePlayer({this.onPosition}) {
    // Speak without claiming the phone's audio: claiming it is what makes
    // recorders pause, and the mic has to stay open.
    unawaited(_route(false));
    _player.onPlayerComplete.listen((_) => _finish());
    _player.onPositionChanged.listen((at) {
      if (_playing) onPosition?.call(at.inMilliseconds);
    });
  }

  bool? _callMode;

  /// In call mode the voice is played as a phone call, which is the sound the
  /// phone knows how to remove from its own microphone.
  Future<void> _route(bool callMode) async {
    if (_callMode == callMode) return;
    _callMode = callMode;
    try {
      await _player.setAudioContext(AudioContext(
        android: AudioContextAndroid(
          contentType: AndroidContentType.speech,
          audioFocus: AndroidAudioFocus.none,
          isSpeakerphoneOn: callMode,
          audioMode: callMode
              ? AndroidAudioMode.inCommunication
              : AndroidAudioMode.normal,
          usageType: callMode
              ? AndroidUsageType.voiceCommunication
              : AndroidUsageType.media,
        ),
        iOS: AudioContextIOS(
          category: AVAudioSessionCategory.playAndRecord,
          options: const {
            AVAudioSessionOptions.defaultToSpeaker,
            AVAudioSessionOptions.mixWithOthers,
          },
        ),
      ));
    } catch (e) {
      AppLogger.w('Audio context not set: $e', tag: 'Voice');
    }
  }

  /// Where playback really is, so the lips can stay with it.
  final void Function(int ms)? onPosition;

  final AudioPlayer _player = AudioPlayer();
  void Function()? _onComplete;
  bool _playing = false;
  bool _held = false;
  Duration _longest = const Duration(minutes: 2);
  int _generation = 0;
  Timer? _overdue;

  bool get isPlaying => _playing;

  Future<bool> play(
    Uint8List mp3, {
    void Function()? onComplete,
    Duration longest = const Duration(minutes: 2),
    bool callMode = false,
  }) async {
    final generation = ++_generation;
    _held = false;
    try {
      await _player.stop();
      await _route(callMode); // headphones may have come or gone
      if (generation != _generation) return true;
      _longest = longest;
      _onComplete = onComplete;
      _playing = true;
      await _player.play(BytesSource(mp3, mimeType: 'audio/mpeg'));
      if (generation != _generation) {
        if (!_playing) await _player.stop(); // cut off while loading
        return true;
      }
      // Some phones never report the end; do not wait for it forever.
      _overdue?.cancel();
      _overdue = Timer(longest, stop);
      return true;
    } catch (e) {
      AppLogger.w('Server voice playback failed: $e', tag: 'Voice');
      if (generation == _generation) {
        _playing = false;
        _onComplete = null;
      }
      return false;
    }
  }

  /// Pauses mid-word; [resume] carries on from there, [stop] gives up.
  Future<void> hold() async {
    if (!_playing || _held) return;
    _held = true;
    _overdue?.cancel();
    try {
      await _player.pause();
    } catch (_) {}
  }

  Future<void> resume() async {
    if (!_playing || !_held) return;
    _held = false;
    _overdue = Timer(_longest, stop);
    try {
      await _player.resume();
    } catch (_) {
      await stop();
    }
  }

  Future<void> stop() async {
    _generation++;
    _held = false;
    try {
      await _player.stop();
    } catch (_) {}
    _finish();
  }

  void _finish() {
    if (!_playing) return;
    _playing = false;
    _overdue?.cancel();
    final cb = _onComplete;
    _onComplete = null;
    cb?.call();
  }

  Future<void> dispose() async {
    await stop();
    await _player.dispose();
  }
}
