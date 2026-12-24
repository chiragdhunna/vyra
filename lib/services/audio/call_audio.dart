import 'package:flutter/services.dart';

/// Puts the phone in call mode, as any calling app does.
///
/// In call mode the phone subtracts its own speaker from the microphone, which
/// is what lets you talk over the character. With headphones there is nothing
/// to subtract, so sound is left alone.
class CallAudio {
  CallAudio._();

  static const _channel = MethodChannel('vyra/audio');

  /// Whether the voice should come out of the loudspeaker in call mode.
  static Future<bool> begin() async {
    try {
      return await _channel.invokeMethod<bool>('begin') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static Future<void> end() async {
    try {
      await _channel.invokeMethod<void>('end');
    } on MissingPluginException {
      // Nothing to undo on this platform.
    } on PlatformException {
      // Same.
    }
  }
}
