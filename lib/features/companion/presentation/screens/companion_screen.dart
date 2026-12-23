import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/env.dart';
import '../../../../core/providers/settings_provider.dart';
import '../../../../core/services/screen_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../avatar/presentation/widgets/vyra_avatar.dart';
import '../../../avatar/providers/avatar_provider.dart';
import '../../../home/presentation/screens/home_screen.dart';
import '../../../live/engine/scene_director.dart';
import '../../../live/models/character.dart';
import '../../../live/widgets/call_overlay.dart';
import '../../../live/widgets/live_scene.dart';
import '../../../live/widgets/self_view_box.dart';
import '../../../settings/presentation/screens/settings_screen.dart';
import '../../../vision/providers/vision_provider.dart';
import '../../../voice/providers/voice_provider.dart';
import '../../providers/companion_provider.dart';
import '../../../../services/backend/realtime_events.dart';

/// A video call with the chosen character.
///
/// They live in their room and get on with things; you talk whenever you like.
/// Tapping cuts in while they speak and shows or hides the controls. Orb mode
/// (Settings) keeps the original, simpler layout.
class CompanionScreen extends ConsumerStatefulWidget {
  const CompanionScreen({super.key});

  @override
  ConsumerState<CompanionScreen> createState() => _CompanionScreenState();
}

class _CompanionScreenState extends ConsumerState<CompanionScreen>
    with WidgetsBindingObserver {
  // Held here because `ref` is off limits by the time dispose() runs.
  late final CompanionController _companion;
  late final VisionController _vision;
  bool _cameraOn = true;
  bool _captionsOn = true;

  @override
  void initState() {
    super.initState();
    _companion = ref.read(companionControllerProvider.notifier);
    _vision = ref.read(visionControllerProvider.notifier);
    WidgetsBinding.instance.addObserver(this);
    ScreenService.keepOn(true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _vision.start();
      _companion.start();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ScreenService.keepOn(false);
    // Hang up once the widget tree has settled; providers cannot change here.
    Future.microtask(() {
      _companion.stop();
      _vision.stop();
    });
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        if (!_away) _resume();
      case AppLifecycleState.inactive:
        // Only covered for a moment: a permission dialog, the notification
        // shade. Closing the camera here is what used to leave it off.
        break;
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _pause();
    }
  }

  bool _away = false; // another screen is open on top of the call

  void _resume() {
    _companion.setForeground(true);
    if (_cameraOn) _vision.start();
  }

  void _pause() {
    _companion.setForeground(false);
    _vision.stop();
  }

  /// Opens another screen with the call on hold: chat has its own microphone
  /// and the camera view its own camera, and a phone can only lend each once.
  Future<void> _visit(Widget screen) async {
    final backend = Env.backendUrl;
    _away = true;
    _pause();
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    _away = false;
    if (!mounted) return;
    if (Env.backendUrl != backend) {
      await _companion.stop();
      if (!mounted) return;
      await _companion.start();
    }
    _resume();
  }

  void _openOptions() {
    final companion = ref.read(companionControllerProvider);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.textMuted.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            ListTile(
              leading: Icon(
                companion.online
                    ? Icons.bolt_rounded
                    : Icons.cloud_off_rounded,
                color: companion.online
                    ? AppColors.success
                    : AppColors.textMuted,
              ),
              title: Text(
                companion.brainLabel.isEmpty
                    ? 'Standalone'
                    : companion.brainLabel,
                style: AppTextStyles.body,
              ),
              subtitle: Text(
                companion.online ? 'Connected' : 'Reconnecting…',
                style: AppTextStyles.caption,
              ),
            ),
            ListTile(
              leading:
                  const Icon(Icons.widgets_outlined, color: AppColors.primarySoft),
              title: Text('Chat & tools', style: AppTextStyles.body),
              onTap: () {
                Navigator.pop(context);
                _visit(const HomeScreen());
              },
            ),
            ListTile(
              leading: const Icon(Icons.settings_outlined,
                  color: AppColors.primarySoft),
              title: Text('Settings', style: AppTextStyles.body),
              onTap: () {
                Navigator.pop(context);
                _visit(const SettingsScreen());
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppColors.sync(context);
    final anime =
        ref.watch(settingsProvider.select((s) => s.animeAvatar));
    return anime ? _buildCall(context) : _buildClassic(context);
  }

  // ------------------------------------------------------------------ //
  // The video call.
  // ------------------------------------------------------------------ //
  Widget _buildCall(BuildContext context) {
    final companion = ref.watch(companionControllerProvider);
    final voice = ref.watch(voiceControllerProvider);
    final character = Character.byId(
        ref.watch(settingsProvider.select((s) => s.characterId)));
    final hearing = voice.isListening && voice.partialText.isNotEmpty;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          LiveScene(
            character: character,
            input: _sceneInput,
            onActivity: _companion.onActivity,
          ),
          CallOverlay(
            character: character,
            status: _statusText(companion, voice, false),
            online: companion.online,
            muted: companion.micMuted,
            cameraOn: _cameraOn,
            captionsOn: _captionsOn,
            caption: hearing ? voice.partialText : companion.caption,
            captionIsUser: hearing || companion.captionIsUser,
            selfView: _cameraOn
                ? _SelfView(controller: _vision, onRetry: _vision.start)
                : null,
            onTapScene: _companion.interrupt,
            onMute: _companion.toggleMute,
            onCamera: _toggleCamera,
            onCaptions: () => setState(() => _captionsOn = !_captionsOn),
            onSend: _companion.sendText,
            onMore: _openOptions,
            onEnd: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }

  SceneInput _sceneInput() {
    final avatar = ref.read(avatarControllerProvider);
    final phase = ref.read(companionControllerProvider).phase;
    final speaking = avatar.activity == AvatarActivity.speaking;
    return SceneInput(
      emotion: avatar.emotion.name,
      gesture: avatar.gesture,
      speaking: speaking,
      thinking: phase == CompanionPhase.thinking,
      listening: avatar.activity == AvatarActivity.listening,
      userVoice:
          avatar.activity == AvatarActivity.listening ? avatar.amplitude : 0,
      mouth: ref.read(lipSyncProvider).shape,
    );
  }

  void _toggleCamera() {
    setState(() => _cameraOn = !_cameraOn);
    _cameraOn ? _vision.start() : _vision.stop();
  }

  // ------------------------------------------------------------------ //
  // Classic orb mode: the original informative layout.
  // ------------------------------------------------------------------ //
  Widget _buildClassic(BuildContext context) {
    final companion = ref.watch(companionControllerProvider);
    final voice = ref.watch(voiceControllerProvider);
    final vision = ref.watch(visionControllerProvider);

    final status = _statusText(companion, voice, vision.faceCount > 0);

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(gradient: AppColors.backgroundGradient),
        child: SafeArea(
          child: Column(
            children: [
              _TopBar(
                brainLabel: companion.brainLabel,
                online: companion.online,
                onTools: () => _visit(const HomeScreen()),
                onSettings: () => _visit(const SettingsScreen()),
              ),
              const Spacer(),
              const VyraAvatarLive(size: 300),
              const SizedBox(height: 14),
              _StatusChip(
                text: status,
                active: companion.online &&
                    (companion.phase == CompanionPhase.listening ||
                        voice.isListening),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: _Caption(companion: companion, voice: voice),
              ),
              const Spacer(),
              _MicButton(
                muted: companion.micMuted,
                listening: companion.phase == CompanionPhase.listening ||
                    voice.isListening,
                onTap: () => ref
                    .read(companionControllerProvider.notifier)
                    .toggleMute(),
              ),
              const SizedBox(height: 10),
              Text(
                companion.micMuted
                    ? 'Tap when you want me to listen again'
                    : "I'm listening — just talk to me",
                style: AppTextStyles.caption,
              ),
              const SizedBox(height: 22),
            ],
          ),
        ),
      ),
    );
  }

  String _statusText(
    CompanionState companion,
    VoiceState voice,
    bool seesYou,
  ) {
    if (companion.micMuted) return 'Paused';
    if (!companion.online) return 'Connecting…';
    if (voice.isSpeaking || companion.phase == CompanionPhase.speaking) {
      return 'Speaking…';
    }
    if (companion.phase == CompanionPhase.thinking) return 'Thinking…';
    // Steady on purpose: the phone's recognizer reopens itself between
    // sentences, and that is not news to the person talking.
    if (companion.phase == CompanionPhase.listening || voice.isListening) {
      return seesYou ? 'With you 👀' : 'Listening…';
    }
    return "I'm here";
  }
}

/// Your own picture. Always says what the camera is doing, so a blank box is
/// never a mystery.
class _SelfView extends ConsumerWidget {
  const _SelfView({required this.controller, required this.onRetry});

  final VisionController controller;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (ready, error, seesYou) = ref.watch(visionControllerProvider
        .select((v) => (v.cameraReady, v.error, v.faceCount > 0)));
    return SelfViewBox(
      error: error,
      seesYou: seesYou,
      onRetry: onRetry,
      preview: ready && controller.cameraController != null
          ? FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: 96,
                height: 96 * controller.cameraController!.value.aspectRatio,
                child: CameraPreview(controller.cameraController!),
              ),
            )
          : null,
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.brainLabel,
    required this.online,
    required this.onTools,
    required this.onSettings,
  });

  final String brainLabel;
  final bool online;
  final VoidCallback onTools;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
      child: Row(
        children: [
          if (brainLabel.isNotEmpty)
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.surface.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    online ? Icons.bolt_rounded : Icons.cloud_off_rounded,
                    size: 14,
                    color: online ? AppColors.success : AppColors.textMuted,
                  ),
                  const SizedBox(width: 5),
                  Text(brainLabel, style: AppTextStyles.caption),
                ],
              ),
            ),
          const Spacer(),
          IconButton(
            tooltip: 'Chat & tools',
            icon: const Icon(Icons.widgets_outlined),
            color: AppColors.textMuted,
            onPressed: onTools,
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            color: AppColors.textMuted,
            onPressed: onSettings,
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.text, required this.active});
  final String text;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(
          color: (active ? AppColors.success : AppColors.textMuted)
              .withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? AppColors.success : AppColors.textMuted,
            ),
          ),
          const SizedBox(width: 8),
          Text(text, style: AppTextStyles.label),
        ],
      ),
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption({required this.companion, required this.voice});

  final CompanionState companion;
  final VoiceState voice;

  @override
  Widget build(BuildContext context) {
    if (voice.isListening) {
      return Text(
        voice.partialText.isEmpty ? 'Go ahead…' : voice.partialText,
        textAlign: TextAlign.center,
        style: AppTextStyles.bodyMuted,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      );
    }
    return Text(
      companion.captionIsUser ? 'You: ${companion.caption}' : companion.caption,
      textAlign: TextAlign.center,
      style: AppTextStyles.body,
      maxLines: 4,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class _MicButton extends StatelessWidget {
  const _MicButton({
    required this.muted,
    required this.listening,
    required this.onTap,
  });

  final bool muted;
  final bool listening;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final active = !muted;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 72,
        height: 72,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: active ? AppColors.brandGradient : null,
          color: active ? null : AppColors.surfaceAlt,
          boxShadow: active
              ? [
                  BoxShadow(
                    color: (listening ? AppColors.accent : AppColors.primary)
                        .withValues(alpha: 0.45),
                    blurRadius: listening ? 30 : 16,
                    spreadRadius: listening ? 4 : 1,
                  ),
                ]
              : null,
        ),
        child: Icon(
          active ? Icons.mic_rounded : Icons.mic_off_rounded,
          color: active ? Colors.white : AppColors.textMuted,
          size: 30,
        ),
      ),
    );
  }
}
