import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../models/character.dart';

/// Everything drawn on top of the person during a call: who it is, what they
/// said, your own camera, and the controls.
class CallOverlay extends StatefulWidget {
  const CallOverlay({
    super.key,
    required this.character,
    required this.status,
    required this.online,
    required this.muted,
    required this.cameraOn,
    required this.captionsOn,
    required this.caption,
    required this.captionIsUser,
    required this.onTapScene,
    required this.onMute,
    required this.onCamera,
    required this.onCaptions,
    required this.onSend,
    required this.onMore,
    required this.onEnd,
    this.selfView,
  });

  final Character character;
  final String status;
  final bool online, muted, cameraOn, captionsOn, captionIsUser;
  final String caption;
  final Widget? selfView;
  final VoidCallback onTapScene, onMute, onCamera, onCaptions, onMore, onEnd;
  final ValueChanged<String> onSend;

  @override
  State<CallOverlay> createState() => _CallOverlayState();
}

class _CallOverlayState extends State<CallOverlay> {
  static const _shade = Color(0xFF160F1F);

  final _text = TextEditingController();
  final _focus = FocusNode();
  late final Timer _clock;
  Timer? _hide;
  int _seconds = 0;
  bool _controls = true;
  bool _typing = false;
  Offset _selfAt = const Offset(16, 84); // from the top right

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(
        const Duration(seconds: 1), (_) => setState(() => _seconds++));
    _restartHide();
  }

  @override
  void dispose() {
    _clock.cancel();
    _hide?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _restartHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 6), () {
      if (mounted && !_typing) setState(() => _controls = false);
    });
  }

  void _tapScene() {
    widget.onTapScene();
    if (_typing) {
      _focus.unfocus();
      setState(() => _typing = false);
    } else {
      setState(() => _controls = !_controls);
    }
    if (_controls) _restartHide();
  }

  void _press(VoidCallback action) {
    action();
    _restartHide();
  }

  void _send() {
    if (_text.text.trim().isEmpty) return;
    widget.onSend(_text.text);
    _text.clear();
  }

  String get _elapsed {
    final m = _seconds ~/ 60;
    return '$m:${(_seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final showBar = _controls || widget.muted || !widget.online;
    return LayoutBuilder(
      builder: (context, box) => Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
                behavior: HitTestBehavior.opaque, onTap: _tapScene),
          ),
          // Scrims keep words readable over any room.
          _scrim(Alignment.topCenter, 150),
          _scrim(Alignment.bottomCenter, 280),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
              child: _header(),
            ),
          ),
          if (widget.selfView != null)
            Positioned(
              top: MediaQuery.paddingOf(context).top + _selfAt.dy,
              right: _selfAt.dx,
              child: GestureDetector(
                onPanUpdate: (d) => setState(() {
                  _selfAt = Offset(
                    (_selfAt.dx - d.delta.dx).clamp(12.0, box.maxWidth - 108),
                    (_selfAt.dy + d.delta.dy).clamp(64.0, box.maxHeight * 0.55),
                  );
                }),
                child: _selfFrame(widget.selfView!),
              ),
            ),
          Align(
            alignment: Alignment.bottomCenter,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.captionsOn && widget.caption.isNotEmpty)
                        _captionText(),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: _typing
                            ? _composer()
                            : showBar
                                ? _bar()
                                : const SizedBox(width: double.infinity),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _scrim(Alignment at, double height) => Align(
        alignment: at,
        child: IgnorePointer(
          child: Container(
            height: height,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: at,
                end: -at,
                colors: [_shade.withValues(alpha: 0.72), _shade.withValues(alpha: 0)],
              ),
            ),
          ),
        ),
      );

  Widget _header() => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.character.name,
                    style: AppTextStyles.headingLarge.copyWith(color: Colors.white)),
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.only(right: 8),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.online ? AppColors.success : AppColors.warning,
                      ),
                    ),
                    Flexible(
                      child: Text(
                        '${widget.status}   $_elapsed',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.label.copyWith(
                          color: Colors.white.withValues(alpha: 0.86),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'More',
            onPressed: widget.onMore,
            icon: const Icon(Icons.more_horiz_rounded, color: Colors.white),
          ),
        ],
      );

  Widget _selfFrame(Widget child) => Container(
        width: 96,
        height: 132,
        decoration: BoxDecoration(
          color: _shade,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withValues(alpha: 0.7), width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      );

  Widget _captionText() => Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: Text(
            widget.caption,
            key: ValueKey(widget.caption),
            textAlign: TextAlign.center,
            maxLines: 5,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.body.copyWith(
              fontSize: 17,
              fontWeight: widget.captionIsUser ? FontWeight.w400 : FontWeight.w600,
              color: widget.captionIsUser
                  ? Colors.white.withValues(alpha: 0.78)
                  : Colors.white,
              shadows: const [Shadow(color: Color(0xCC160F1F), blurRadius: 10)],
            ),
          ),
        ),
      );

  Widget _bar() => Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _round(
            widget.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
            widget.muted ? 'Unmute' : 'Mute',
            () => _press(widget.onMute),
            lit: widget.muted,
          ),
          _round(
            widget.cameraOn ? Icons.videocam_rounded : Icons.videocam_off_rounded,
            widget.cameraOn ? 'Turn camera off' : 'Turn camera on',
            () => _press(widget.onCamera),
            lit: !widget.cameraOn,
          ),
          _round(
            Icons.keyboard_rounded,
            'Type instead',
            () {
              setState(() => _typing = true);
              _focus.requestFocus();
            },
          ),
          _round(
            widget.captionsOn
                ? Icons.closed_caption_rounded
                : Icons.closed_caption_disabled_rounded,
            widget.captionsOn ? 'Hide captions' : 'Show captions',
            () => _press(widget.onCaptions),
            lit: !widget.captionsOn,
          ),
          _round(Icons.call_end_rounded, 'End call', widget.onEnd,
              fill: const Color(0xFFE5484D)),
        ],
      );

  Widget _round(IconData icon, String label, VoidCallback onTap,
      {bool lit = false, Color? fill}) {
    return Tooltip(
      message: label,
      child: Material(
        color: fill ?? (lit ? Colors.white : Colors.white.withValues(alpha: 0.2)),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 56,
            height: 56,
            child: Icon(icon,
                size: 25,
                semanticLabel: label,
                color: lit && fill == null ? _shade : Colors.white),
          ),
        ),
      ),
    );
  }

  Widget _composer() => TextField(
        controller: _text,
        focusNode: _focus,
        textInputAction: TextInputAction.send,
        onSubmitted: (_) {
          _send();
          _focus.requestFocus();
        },
        style: AppTextStyles.body.copyWith(color: Colors.white),
        decoration: InputDecoration(
          hintText: 'Message ${widget.character.name}',
          hintStyle: AppTextStyles.body
              .copyWith(color: Colors.white.withValues(alpha: 0.65)),
          filled: true,
          fillColor: _shade.withValues(alpha: 0.85),
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
          contentPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
          suffixIcon: IconButton(
            tooltip: 'Send',
            onPressed: _send,
            icon: Icon(Icons.send_rounded, color: widget.character.accent),
          ),
        ),
      );
}
