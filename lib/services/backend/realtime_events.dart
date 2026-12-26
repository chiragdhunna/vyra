/// Typed events for the vyra-backend `/realtime` websocket protocol.
///
/// Wire format (mirrors `app/realtime/protocol.py` in vyra-backend):
///  * text frames  — JSON `{"type": ..., ...}` both directions
///  * binary frames — raw mic audio, PCM16 mono LE @16 kHz (client → server)
library;

import 'dart:convert';
import 'dart:typed_data';

/// What Vyra's brain is doing right now (server-driven).
enum CompanionPhase { connecting, listening, thinking, speaking, idle, offline }

CompanionPhase phaseFromWire(String value) => switch (value) {
      'listening' => CompanionPhase.listening,
      'thinking' => CompanionPhase.thinking,
      'speaking' => CompanionPhase.speaking,
      'idle' => CompanionPhase.idle,
      _ => CompanionPhase.listening,
    };

/// A parsed server → client event.
sealed class RealtimeEvent {
  const RealtimeEvent();

  static RealtimeEvent? decode(String raw) {
    final Object? data;
    try {
      data = jsonDecode(raw);
    } catch (_) {
      return null;
    }
    if (data is! Map) return null;
    final map = data.cast<String, dynamic>();
    switch (map['type'] as String? ?? '') {
      case 'session.ready':
        return SessionReady(
          provider: (map['provider'] as String?) ?? '?',
          model: (map['model'] as String?) ?? '?',
          serverStt: map['stt'] == 'server',
          serverTts: map['tts'] == 'server',
          visionFrames: (map['vision_frames'] as bool?) ?? false,
          frameIntervalSeconds:
              (map['vision_frame_interval'] as num?)?.toDouble() ?? 20.0,
          visionOnDemand: (map['vision_on_demand'] as bool?) ?? false,
          visionLocal: (map['vision_local'] as bool?) ?? false,
        );
      case 'state':
        return StateChanged(phaseFromWire((map['value'] as String?) ?? ''));
      case 'user.final':
        return UserFinal((map['text'] as String?) ?? '');
      case 'assistant.say':
        return AssistantSay(
          id: (map['id'] as num?)?.toInt() ?? 0,
          text: (map['text'] as String?) ?? '',
          emotion: (map['emotion'] as String?) ?? 'neutral',
          proactive: (map['proactive'] as bool?) ?? false,
          gesture: (map['gesture'] as String?) ?? '',
        );
      case 'assistant.more':
        return AssistantMore(
          id: (map['id'] as num?)?.toInt() ?? 0,
          text: (map['text'] as String?) ?? '',
          emotion: (map['emotion'] as String?) ?? 'neutral',
        );
      case 'assistant.end':
        return AssistantEnd((map['id'] as num?)?.toInt() ?? 0);
      case 'assistant.audio':
        return AssistantAudio(
          id: (map['id'] as num?)?.toInt() ?? 0,
          text: (map['text'] as String?) ?? '',
          // An older backend sends the line whole and never says it ended.
          whole: map['part'] == null,
          audio: (map['audio_b64'] as String?) is String &&
                  (map['audio_b64'] as String).isNotEmpty
              ? base64Decode(map['audio_b64'] as String)
              : null,
          words: [
            for (final w in (map['words'] as List?) ?? const [])
              if (w is List && w.length == 2 && w[0] is num && w[1] is num)
                [(w[0] as num).toInt(), (w[1] as num).toInt()],
          ],
        );
      case 'tts.interrupt':
        return TtsInterrupt((map['id'] as num?)?.toInt() ?? 0);
      case 'tts.hold':
        return const TtsHold();
      case 'tts.resume':
        return const TtsResume();
      case 'scene.do':
        return SceneDo((map['activity'] as String?) ?? '');
      case 'vision.look':
        return const VisionLook();
      case 'error':
        return ServerError((map['message'] as String?) ?? 'unknown error');
      case 'pong':
        return const Pong();
      default:
        return null; // forward-compatible: ignore unknown events
    }
  }
}

class SessionReady extends RealtimeEvent {
  final String provider;
  final String model;
  final bool serverStt;

  /// Her voice is synthesized on the backend (neural) vs device TTS.
  final bool serverTts;

  /// The backend has a vision LLM: send periodic frame glimpses.
  final bool visionFrames;
  final double frameIntervalSeconds;

  /// It asks for a picture when it wants one, so none need sending otherwise.
  final bool visionOnDemand;

  /// The looking happens on the user's own PC; pictures go no further.
  final bool visionLocal;

  const SessionReady({
    required this.provider,
    required this.model,
    required this.serverStt,
    this.serverTts = false,
    this.visionFrames = false,
    this.frameIntervalSeconds = 20.0,
    this.visionOnDemand = false,
    this.visionLocal = false,
  });
}

class StateChanged extends RealtimeEvent {
  final CompanionPhase phase;
  const StateChanged(this.phase);
}

class UserFinal extends RealtimeEvent {
  final String text;
  const UserFinal(this.text);
}

class AssistantSay extends RealtimeEvent {
  final int id;
  final String text;
  final String emotion;
  final bool proactive;

  /// Optional pose the avatar should play with this line (wave, laugh, …).
  final String gesture;

  const AssistantSay({
    required this.id,
    required this.text,
    required this.emotion,
    required this.proactive,
    this.gesture = '',
  });
}

/// The line being spoken goes on. [text] is all of it so far.
class AssistantMore extends RealtimeEvent {
  final int id;
  final String text;
  final String emotion;
  const AssistantMore(
      {required this.id, required this.text, this.emotion = 'neutral'});
}

/// Every sentence of this line has been sent.
class AssistantEnd extends RealtimeEvent {
  final int id;
  const AssistantEnd(this.id);
}

/// Her synthesized voice for one sentence of a line. [audio] == null means synthesis
/// failed server-side — play the line with device TTS instead.
class AssistantAudio extends RealtimeEvent {
  final int id;
  final Uint8List? audio;

  /// `[start ms, text offset]` for each word, for the lips.
  final List<List<int>> words;

  /// The words in this piece; the offsets in [words] count from its start.
  final String text;
  final bool whole;
  const AssistantAudio({
    required this.id,
    this.audio,
    this.words = const [],
    this.text = '',
    this.whole = true,
  });
}

class TtsInterrupt extends RealtimeEvent {
  final int id;
  const TtsInterrupt(this.id);
}

/// Maybe you are talking: pause the voice until it is sure.
class TtsHold extends RealtimeEvent {
  const TtsHold();
}

/// It was nothing: carry on from the same syllable.
class TtsResume extends RealtimeEvent {
  const TtsResume();
}

/// Act this out in the room now, because you asked for it.
class SceneDo extends RealtimeEvent {
  final String activity;
  const SceneDo(this.activity);
}

/// It would like to see you as you are right now.
class VisionLook extends RealtimeEvent {
  const VisionLook();
}

class ServerError extends RealtimeEvent {
  final String message;
  const ServerError(this.message);
}

class Pong extends RealtimeEvent {
  const Pong();
}

/// Client → server event encoders.
abstract final class ClientEvents {
  static String sessionStart({
    String? userName,
    int sampleRate = 16000,
    bool greet = true,
    bool clientStt = false,
    String? character,
    List<Map<String, String>> history = const [],
  }) =>
      jsonEncode({
        'type': 'session.start',
        if (userName != null && userName.isNotEmpty) 'user_name': userName,
        'sample_rate': sampleRate,
        'greet': greet,
        'client_stt': clientStt,
        'can_hold': true,
        'can_stream': true,
        if (character != null) 'character': character,
        if (history.isNotEmpty) 'history': history,
      });

  static String visionState({
    required bool present,
    required bool smiling,
    double eyesOpen = 1.0,
  }) =>
      jsonEncode({
        'type': 'vision.state',
        'present': present,
        'smiling': smiling,
        'eyes_open': double.parse(eyesOpen.toStringAsFixed(2)),
      });

  static String visionFrame(Uint8List jpeg) => jsonEncode({
        'type': 'vision.frame',
        'jpeg_b64': base64Encode(jpeg),
      });

  static String userText(String text) =>
      jsonEncode({'type': 'user.text', 'text': text});

  static String ttsState({required bool playing, int? id}) => jsonEncode(
      {'type': 'tts.state', 'playing': playing, if (id != null) 'id': id});

  static String micState({required bool muted}) =>
      jsonEncode({'type': 'mic.state', 'muted': muted});

  static String sceneState(String activity) =>
      jsonEncode({'type': 'scene.state', 'activity': activity});

  static String ping() => jsonEncode({'type': 'ping'});
}
