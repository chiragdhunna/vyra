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
    unawaited(_player
        .setAudioContext(AudioContext(
          android: const AudioContextAndroid(
            contentType: AndroidContentType.speech,
            audioFocus: AndroidAudioFocus.none,
          ),
          iOS: AudioContextIOS(
            category: AVAudioSessionCategory.playAndRecord,
            options: const {
              AVAudioSessionOptions.defaultToSpeaker,
              AVAudioSessionOptions.mixWithOthers,
            },
          ),
        ))
        .catchError((Object e) =>
            AppLogger.w('Audio context not set: $e', tag: 'Voice')));
    _player.onPlayerComplete.listen((_) => _finish());
    _player.onPositionChanged.listen((at) {
      if (_playing) onPosition?.call(at.inMilliseconds);
    });
  }

  /// Where playback really is, so the lips can stay with it.
  final void Function(int ms)? onPosition;

  final AudioPlayer _player = AudioPlayer();
  void Function()? _onComplete;
  bool _playing = false;
  int _generation = 0;
  Timer? _overdue;

  bool get isPlaying => _playing;

  Future<bool> play(
    Uint8List mp3, {
    void Function()? onComplete,
    Duration longest = const Duration(minutes: 2),
  }) async {
    final generation = ++_generation;
    try {
      await _player.stop();
      if (generation != _generation) return true;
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

  Future<void> stop() async {
    _generation++;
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
