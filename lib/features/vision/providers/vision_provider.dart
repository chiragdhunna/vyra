import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import 'package:permission_handler/permission_handler.dart';

import '../../../core/services/permission_service.dart';
import '../../../core/utils/app_logger.dart';
import '../../../services/vision/face_detection_service.dart';
import '../../../services/vision/frame_encoder.dart';
import '../../avatar/models/avatar_emotion.dart';
import '../../avatar/providers/avatar_provider.dart';

final faceDetectionServiceProvider =
    Provider<FaceDetectionService>((ref) => FaceDetectionService.instance);

@immutable
class VisionState {
  final bool initializing;
  final bool active;
  final bool cameraReady;
  final String? error;
  final int faceCount;
  final double smileProbability;

  /// 0..1 how open the eyes look (1 = wide awake). Drives Vyra's
  /// "you look tired" awareness on the backend.
  final double eyesOpen;
  final List<Rect> faceRects;
  final Size imageSize;
  final InputImageRotation rotation;
  final CameraLensDirection lensDirection;

  const VisionState({
    this.initializing = false,
    this.active = false,
    this.cameraReady = false,
    this.error,
    this.faceCount = 0,
    this.smileProbability = 0,
    this.eyesOpen = 1.0,
    this.faceRects = const [],
    this.imageSize = Size.zero,
    this.rotation = InputImageRotation.rotation0deg,
    this.lensDirection = CameraLensDirection.front,
  });

  VisionState copyWith({
    bool? initializing,
    bool? active,
    bool? cameraReady,
    String? error,
    int? faceCount,
    double? smileProbability,
    double? eyesOpen,
    List<Rect>? faceRects,
    Size? imageSize,
    InputImageRotation? rotation,
    CameraLensDirection? lensDirection,
    bool clearError = false,
  }) =>
      VisionState(
        initializing: initializing ?? this.initializing,
        active: active ?? this.active,
        cameraReady: cameraReady ?? this.cameraReady,
        error: clearError ? null : (error ?? this.error),
        faceCount: faceCount ?? this.faceCount,
        smileProbability: smileProbability ?? this.smileProbability,
        eyesOpen: eyesOpen ?? this.eyesOpen,
        faceRects: faceRects ?? this.faceRects,
        imageSize: imageSize ?? this.imageSize,
        rotation: rotation ?? this.rotation,
        lensDirection: lensDirection ?? this.lensDirection,
      );
}

/// Owns the camera lifecycle and streams frames through ML Kit, then makes
/// Vyra react to the user's presence and smile. Frames are throttled (one in
/// flight at a time) to keep things smooth.
class VisionController extends StateNotifier<VisionState> {
  VisionController(this._ref) : super(const VisionState());

  static const notAllowed = 'Camera permission is off';

  final Ref _ref;
  CameraController? _camera;
  bool _busy = false;
  void Function(Uint8List jpeg)? _frameRequest;
  CameraLensDirection _lens = CameraLensDirection.front;
  AvatarEmotion _lastEmotion = AvatarEmotion.neutral;

  // Incremented on every start()/stop(); lets an in-flight async start() detect
  // that it was superseded (e.g. the screen was left) and tear its camera down
  // instead of leaking it.
  int _session = 0;
  Future<void> _closing = Future<void>.value();

  CameraController? get cameraController => _camera;
  FaceDetectionService get _service =>
      _ref.read(faceDetectionServiceProvider);
  AvatarController get _avatar =>
      _ref.read(avatarControllerProvider.notifier);

  Future<void> start() async {
    if (state.active || state.initializing) return;
    final session = ++_session;
    state = state.copyWith(initializing: true, clearError: true);
    CameraController? controller;
    try {
      // One permission dialog at a time: asked alongside the mic, Android
      // drops one of them and the camera never opens.
      final allowed =
          await PermissionService.instance.request(Permission.camera);
      if (session != _session) return;
      if (!allowed.isGranted) {
        state = state.copyWith(
            initializing: false, error: notAllowed);
        return;
      }
      await _closing; // let the previous session release the hardware
      if (session != _session) return;
      final cameras = await availableCameras();
      if (session != _session) return; // superseded by stop()/start()
      if (cameras.isEmpty) {
        state = state.copyWith(
            initializing: false, error: 'No camera found');
        return;
      }
      final desc = cameras.firstWhere(
        (c) => c.lensDirection == _lens,
        orElse: () => cameras.first,
      );
      _lens = desc.lensDirection;
      controller = CameraController(
        desc,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup:
            Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
      );
      await controller.initialize();
      // Bail out (and release) if we left the screen while initializing.
      if (session != _session || !mounted) {
        await controller.dispose();
        return;
      }
      await controller.startImageStream(_process);
      if (session != _session) {
        try {
          await controller.stopImageStream();
        } catch (_) {}
        await controller.dispose();
        return;
      }
      // Only now does the controller become the live camera.
      _camera = controller;
      state = state.copyWith(
        initializing: false,
        active: true,
        cameraReady: true,
        lensDirection: _lens,
      );
    } catch (e, st) {
      AppLogger.e('Camera start failed', error: e, stackTrace: st, tag: 'Vision');
      try {
        await controller?.dispose();
      } catch (_) {}
      if (session == _session) {
        state = state.copyWith(
          initializing: false,
          error: 'Camera is busy or unavailable',
        );
      }
    }
  }

  /// One-shot frame grab: the NEXT camera frame is downscaled to a small
  /// JPEG and handed to [onJpeg] (used for the backend's vision glimpse).
  /// Zero steady-state cost — nothing is copied unless requested.
  ///
  /// With [ifChanged] nothing is sent while the scene stays the same, so
  /// whoever is looking gets to rest. A still scene is resent now and then.
  void requestFrame(void Function(Uint8List jpeg) onJpeg,
      {bool ifChanged = false}) {
    if (!state.active && !state.initializing) return; // the camera is off
    if (ifChanged && _frameRequest != null) return; // a sure one is waiting
    _onlyIfChanged = ifChanged;
    _frameRequest = onJpeg;
  }

  bool _onlyIfChanged = false;
  Uint8List? _lastSent;
  DateTime _lastSentAt = DateTime.fromMillisecondsSinceEpoch(0);
  static const _resend = Duration(seconds: 15);

  bool _worthSending(CameraImage image) {
    final signature = frameSignature(image);
    final now = DateTime.now();
    if (_onlyIfChanged &&
        now.difference(_lastSentAt) < _resend &&
        !sceneChanged(_lastSent, signature)) {
      return false;
    }
    _lastSent = signature;
    _lastSentAt = now;
    return true;
  }

  Future<void> _process(CameraImage image) async {
    if (_busy || !mounted || _camera == null) return;
    _busy = true;
    try {
      final frameRequest = _frameRequest;
      // The first analysed frame tells us which way is up.
      if (frameRequest != null && state.imageSize != Size.zero) {
        _frameRequest = null;
        if (_worthSending(image)) {
          // Not awaited: faces keep being tracked while the picture is made.
          encodeCameraFrame(image, rotation: state.rotation.rawValue)
              .then((jpeg) {
            if (jpeg != null && mounted && _camera != null) frameRequest(jpeg);
          });
        }
      }
      final input =
          _service.inputImageFromCamera(image, _camera!, _camera!.description);
      if (input == null) return;
      final faces = await _service.detect(input);
      if (!mounted) return;

      var smile = 0.0;
      var eyes = 1.0;
      for (final f in faces) {
        final p = f.smilingProbability ?? 0;
        if (p > smile) smile = p;
        final left = f.leftEyeOpenProbability;
        final right = f.rightEyeOpenProbability;
        if (left != null && right != null) {
          eyes = math.min(eyes, (left + right) / 2);
        }
      }
      if (faces.isEmpty) eyes = 1.0;
      state = state.copyWith(
        faceCount: faces.length,
        smileProbability: smile,
        eyesOpen: eyes,
        faceRects: faces.map((f) => f.boundingBox).toList(),
        imageSize: input.metadata?.size ?? state.imageSize,
        rotation: input.metadata?.rotation ?? state.rotation,
      );
      _react(faces.length, smile);
    } finally {
      _busy = false;
    }
  }

  void _react(int count, double smile) {
    final target = count == 0
        ? AvatarEmotion.neutral
        : (smile > 0.6 ? AvatarEmotion.happy : AvatarEmotion.caring);
    if (target != _lastEmotion) {
      _lastEmotion = target;
      // Never pull a face over the top of what they are saying.
      final busy = _ref.read(avatarControllerProvider).activity;
      if (busy == AvatarActivity.speaking || busy == AvatarActivity.thinking) {
        return;
      }
      _avatar.react(target);
    }
  }

  Future<void> switchCamera() async {
    _lens = _lens == CameraLensDirection.front
        ? CameraLensDirection.back
        : CameraLensDirection.front;
    await stop();
    await start();
  }

  Future<void> stop() async {
    _session++; // invalidate any in-flight start()
    final cam = _camera;
    _camera = null;
    _frameRequest = null;
    if (mounted) {
      state = state.copyWith(
        initializing: false, // or a cancelled start would block the next one
        clearError: true,
        active: false,
        cameraReady: false,
        faceCount: 0,
        faceRects: const [],
      );
    }
    try {
      _avatar.react(AvatarEmotion.neutral, activity: AvatarActivity.idle);
    } catch (_) {}
    if (cam == null) return;
    final released = Completer<void>();
    _closing = released.future;
    // Always attempt to stop the stream (the isStreamingImages flag can be
    // stale, and disposing while a stream is live can leave the camera open),
    // then always dispose — dispose() is what frees the hardware and clears the
    // "camera in use" indicator. Both are guarded independently.
    try {
      await cam.stopImageStream();
    } catch (e) {
      AppLogger.w('stopImageStream failed: $e', tag: 'Vision');
    }
    try {
      await cam.dispose();
    } catch (e) {
      AppLogger.w('camera dispose failed: $e', tag: 'Vision');
    }
    released.complete();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}

final visionControllerProvider =
    StateNotifierProvider<VisionController, VisionState>(
  (ref) => VisionController(ref),
);
