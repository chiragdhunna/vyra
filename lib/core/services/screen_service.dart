import 'package:flutter/services.dart';

/// Keeps the screen on during a call, as any video call does. Without it the
/// phone locks after a while, and locking takes the mic and camera with it.
class ScreenService {
  ScreenService._();

  static const _channel = MethodChannel('vyra/screen');

  static Future<void> keepOn(bool on) async {
    try {
      await _channel.invokeMethod<void>('keepOn', on);
    } on MissingPluginException {
      // Not implemented on this platform; the call still works.
    } on PlatformException {
      // Same.
    }
  }
}
