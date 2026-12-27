import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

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
import '../../../live/person/person_scene.dart';
import '../../../live/widgets/call_overlay.dart';
import '../../../live/widgets/live_scene.dart';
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
  bool? _captions; // null until they choose; a lifelike call starts without
  final _scene = GlobalKey();

  @override
  void initState() {
    super.initState();
    _companion = ref.read(companionControllerProvider.notifier);
    _vision = ref.read(visionControllerProvider.notifier);
    _companion.onPerform = (activity) =>
        (_scene.currentState as Performer?)?.perform(activity);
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
    _companion.onPerform = null;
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

  /// Asked once, in plain words, because these pictures leave the phone.
  Future<void> _offerSight() async {
    final name = Character.byId(ref.read(settingsProvider).characterId).name;
    final allow = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text('Let $name see you?'),
        content: Text(
          ref.read(companionControllerProvider).sightIsLocal
              ? 'During a call, a small picture from your front camera goes '
                  'to your own PC every few seconds. A model on that PC works '
                  'out what you are doing and how you look, and the picture '
                  'is thrown away.\n\n'
                  'Pictures never go online. A short description, such as '
                  '"eating, looks tired", does go to the AI model that '
                  'answers you. You can change this in Settings or turn the '
                  'camera off during a call.'
              : 'While you are on a call, small pictures from your front '
                  'camera go to your PC, and from there to the online AI '
                  'model that answers you. That way it can tell what you are '
                  'doing and how you look.\n\n'
                  'Vyra does not save them, but free AI services may keep '
                  'what they receive. You can change this in Settings or turn '
                  'the camera off during a call.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Allow'),
          ),
        ],
      ),
    );
    await _companion.answerSight(allow ?? false);
  }

  /// Why they cannot see you, and what puts it right. Turning the camera off
  /// yourself needs no explaining.
  CallNotice? _blindNotice(String name, String? cameraError) {
    final companion = ref.watch(companionControllerProvider);
    final allowed = ref.watch(settingsProvider.select((s) => s.shareGlimpses));
    if (!_cameraOn || !companion.canLook || companion.offersSight) return null;
    if (!allowed) {
      return CallNotice("$name can't see you", 'Let them', _offerSight);
    }
    if (cameraError == null) return null;
    if (cameraError == VisionController.notAllowed) {
      return CallNotice("$name can't see you. Camera access is off.",
          'Open settings', openAppSettings);
    }
    return CallNotice("$name can't see you. The camera didn't open.",
        'Try again', _vision.start);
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
    ref.listen(companionControllerProvider.select((s) => s.offersSight),
        (_, offers) {
      if (offers) _offerSight();
    });
    final call = ref.watch(settingsProvider.select((s) => s.callAvatar));
    return call ? _buildCall(context) : _buildClassic(context);
  }

  // ------------------------------------------------------------------ //
  // The video call.
  // ------------------------------------------------------------------ //
  Widget _buildCall(BuildContext context) {
    final companion = ref.watch(companionControllerProvider);
    final voice = ref.watch(voiceControllerProvider);
    final character = Character.byId(
        ref.watch(settingsProvider.select((s) => s.characterId)));
    final (seeing, cameraError) = ref.watch(
        visionControllerProvider.select((v) => (v.cameraReady, v.error)));
    final sharing = seeing &&
        companion.backendMode &&
        ref.watch(settingsProvider.select((s) => s.shareGlimpses));
    final drawn = ref.watch(settingsProvider.select((s) => s.drawnAvatar));
    final hearing = voice.isListening && voice.partialText.isNotEmpty;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (drawn)
            LiveScene(
              key: _scene,
              character: character,
              input: _sceneInput,
              onActivity: _companion.onActivity,
            )
          else
            PersonScene(
              key: _scene,
              character: character,
              input: _sceneInput,
              onActivity: _companion.onActivity,
            ),
          CallOverlay(
            character: character,
            status: _cameraOn && cameraError != null
                ? cameraError
                : _statusText(companion, voice, false, lifelike: !drawn),
            quiet: !drawn,
            sharing: sharing,
            notice: _blindNotice(character.name, cameraError),
            online: companion.online,
            muted: companion.micMuted,
            cameraOn: _cameraOn,
            captionsOn: _captions ?? drawn,
            caption: hearing ? voice.partialText : companion.caption,
            captionIsUser: hearing || companion.captionIsUser,
            onTapScene: _companion.cutIn,
            onMute: _companion.toggleMute,
            onCamera: _toggleCamera,
            onCaptions: () =>
                setState(() => _captions = !(_captions ?? drawn)),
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
    bool seesYou, {
    bool lifelike = false,
  }) {
    if (companion.micMuted) return 'Paused';
    if (!companion.online) return 'Connecting…';
    // Nobody's name says "thinking" on a real call; their face does.
    if (lifelike) return '';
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
