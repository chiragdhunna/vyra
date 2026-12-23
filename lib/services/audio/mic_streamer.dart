import 'dart:async';
import 'dart:typed_data';

import 'package:record/record.dart';

import '../../core/utils/app_logger.dart';

/// Continuous microphone capture for the realtime companion.
///
/// Opens once and stays open for the whole call: the backend decides when you
/// started and stopped talking. Two settings keep it that way. Interruptions
/// are ignored, because the default pauses recording for good the moment any
/// other sound plays, the character's own voice included. And Bluetooth is
/// left alone, because negotiating a headset cuts the stream while it settles.
///
/// Hardware echo cancellation is requested; the backend adds its own guard.
class MicStreamer {
  MicStreamer({this.sampleRate = 16000});

  final int sampleRate;
  final AudioRecorder _recorder = AudioRecorder();
  StreamSubscription<Uint8List>? _subscription;
  int _generation = 0; // a stop() during start() must win
  bool _starting = false;
  bool _running = false;
  DateTime _lastAudio = DateTime.now();

  bool get isRunning => _running;

  /// Whether sound is really arriving, not merely expected.
  bool get isAlive =>
      _starting ||
      (_running &&
          DateTime.now().difference(_lastAudio) < const Duration(seconds: 4));

  /// Starts streaming raw PCM16 chunks to [onAudio]. Returns false when the
  /// microphone is not available to us.
  Future<bool> start(void Function(Uint8List pcm) onAudio) async {
    if (_running || _starting) return true;
    final generation = ++_generation;
    _starting = true;
    try {
      if (!await _recorder.hasPermission()) {
        AppLogger.w('Mic permission not granted', tag: 'Mic');
        return false;
      }
      if (generation != _generation) return true;
      final stream = await _recorder.startStream(
        RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: sampleRate,
          numChannels: 1,
          echoCancel: true,
          noiseSuppress: true,
          autoGain: true,
          audioInterruption: AudioInterruptionMode.none,
          androidConfig: const AndroidRecordConfig(
            audioSource: AndroidAudioSource.voiceCommunication,
            manageBluetooth: false,
          ),
        ),
      );
      if (generation != _generation) {
        await _recorder.stop();
        return true;
      }
      _lastAudio = DateTime.now();
      _running = true;
      _subscription = stream.listen(
        (pcm) {
          _lastAudio = DateTime.now();
          onAudio(pcm);
        },
        onError: (Object e) {
          AppLogger.w('Mic stream error: $e', tag: 'Mic');
          if (generation == _generation) _running = false;
        },
        onDone: () {
          if (generation == _generation) _running = false;
        },
      );
      return true;
    } catch (e, st) {
      AppLogger.e('Mic stream start failed', error: e, stackTrace: st, tag: 'Mic');
      return false;
    } finally {
      if (generation == _generation) _starting = false;
    }
  }

  Future<void> stop() async {
    _generation++;
    _starting = false;
    _running = false;
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
    try {
      await _recorder.stop();
    } catch (_) {}
  }

  Future<void> dispose() async {
    await stop();
    await _recorder.dispose();
  }
}
