import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

/// One camera frame, copied so it can be worked on away from the UI.
@immutable
class RawFrame {
  const RawFrame({
    required this.bytes,
    required this.width,
    required this.height,
    required this.rowStride,
    required this.nv21,
    required this.rotation,
  });

  final Uint8List bytes;
  final int width, height, rowStride;
  final bool nv21; // Android; otherwise BGRA from iOS

  /// Clockwise degrees that turn the sensor's picture the right way up.
  final int rotation;
}

/// Turns a camera frame into a small upright JPEG (some tens of KB) without
/// making the character stutter: the work happens on another thread.
Future<Uint8List?> encodeCameraFrame(CameraImage image,
    {required int rotation}) async {
  final nv21 = switch (image.format.group) {
    ImageFormatGroup.nv21 => true,
    ImageFormatGroup.bgra8888 => false,
    _ => null,
  };
  if (nv21 == null || image.planes.isEmpty) return null;
  final plane = image.planes.first;
  return compute(
    encodeRawFrame,
    RawFrame(
      bytes: Uint8List.fromList(plane.bytes),
      width: image.width,
      height: image.height,
      rowStride: plane.bytesPerRow,
      nv21: nv21,
      rotation: rotation,
    ),
  );
}

/// A tiny fingerprint of a frame: brightness at a few hundred points. Cheap
/// enough to take every time, and enough to tell whether anything moved.
Uint8List frameSignature(CameraImage image) {
  const across = 20, down = 15;
  final plane = image.planes.first;
  final step = image.format.group == ImageFormatGroup.bgra8888 ? 4 : 1;
  final out = Uint8List(across * down);
  for (var j = 0; j < down; j++) {
    final row = (image.height * (j + 0.5) / down).floor() * plane.bytesPerRow;
    for (var i = 0; i < across; i++) {
      final at = row + (image.width * (i + 0.5) / across).floor() * step;
      if (at < plane.bytes.length) out[j * across + i] = plane.bytes[at];
    }
  }
  return out;
}

/// Whether two fingerprints show a different scene. Brightness drifts and
/// sensors are noisy, so it takes a few points that changed a lot.
bool sceneChanged(Uint8List? before, Uint8List after) {
  if (before == null || before.length != after.length) return true;
  var moved = 0;
  for (var i = 0; i < after.length; i++) {
    if ((after[i] - before[i]).abs() > 22) moved++;
  }
  return moved > after.length * 0.05;
}

/// The longest side sent. Enough to read a face and see what is in a hand.
const _longest = 512;

Uint8List? encodeRawFrame(RawFrame f) {
  try {
    final longSide = f.width > f.height ? f.width : f.height;
    final scale = longSide > _longest ? longSide / _longest : 1.0;
    final outW = (f.width / scale).floor();
    final outH = (f.height / scale).floor();
    final out = img.Image(width: outW, height: outH);
    final uvStart = f.rowStride * f.height;
    final bytes = f.bytes;

    for (var oy = 0; oy < outH; oy++) {
      final y = (oy * scale).floor();
      for (var ox = 0; ox < outW; ox++) {
        final x = (ox * scale).floor();
        if (!f.nv21) {
          final i = y * f.rowStride + x * 4;
          if (i + 2 >= bytes.length) continue;
          out.setPixelRgb(ox, oy, bytes[i + 2], bytes[i + 1], bytes[i]);
          continue;
        }
        final luma = bytes[y * f.rowStride + x];
        // NV21: interleaved VU pairs at quarter resolution after the Y plane.
        final uv = uvStart + (y >> 1) * f.rowStride + (x & ~1);
        final v = (uv < bytes.length ? bytes[uv] : 128) - 128;
        final u = (uv + 1 < bytes.length ? bytes[uv + 1] : 128) - 128;
        out.setPixelRgb(
          ox,
          oy,
          (luma + 1.402 * v).round().clamp(0, 255),
          (luma - 0.344136 * u - 0.714136 * v).round().clamp(0, 255),
          (luma + 1.772 * u).round().clamp(0, 255),
        );
      }
    }
    final upright =
        f.rotation % 360 == 0 ? out : img.copyRotate(out, angle: f.rotation);
    return img.encodeJpg(upright, quality: 72);
  } catch (_) {
    return null;
  }
}
