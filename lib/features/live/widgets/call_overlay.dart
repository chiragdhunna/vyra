import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../models/character.dart';

/// Something worth knowing during a call, with the button that fixes it.
class CallNotice {
  const CallNotice(this.text, this.action, this.onAction);

  final String text, action;
  final VoidCallback onAction;
}

/// Everything drawn on top of the person during a call: who it is, what they
/// said, and the controls.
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
    this.sharing = false,
    this.quiet = false,
    this.notice,
  });

  final Character character;
  final String status;
  final bool online, muted, cameraOn, captionsOn, captionIsUser;
  final String caption;

  /// They can see you: pictures may leave the phone during this call.
  final bool sharing;

  /// Like a real call: once the controls are gone, nothing else is left on
  /// the picture except the sign that they can see you.
  final bool quiet;

  /// Stays until it is dealt with or waved away.
  final CallNotice? notice;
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
  String _sent = ''; // the last typed message, so it is seen to have gone
  String? _waved; // the notice they closed

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() => _seconds++),
    );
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
    if (_typing) {
      _focus.unfocus();
      setState(() {
        _typing = false;
        _sent = '';
      });
    } else {
      widget.onTapScene();
      setState(() => _controls = !_controls);
    }
    if (_controls) _restartHide();
  }

  void _press(VoidCallback action) {
    action();
    _restartHide();
  }

  void _send() {
    final text = _text.text.trim();
    if (text.isEmpty || !widget.online) return; // keep it until it can go
    widget.onSend(text);
    _text.clear();
    setState(() => _sent = text);
  }

  String get _elapsed {
    final m = _seconds ~/ 60;
    return '$m:${(_seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final showBar = _controls || widget.muted || !widget.online;
    final bare = widget.quiet && !showBar && !_typing;
    // Someone who types may not be able to listen either, so let them read.
    final captioned =
        widget.caption.isNotEmpty &&
        (widget.captionsOn || (_typing && !widget.captionIsUser));
    final notice = widget.notice?.text == _waved ? null : widget.notice;
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _tapScene,
          ),
        ),
        // Scrims keep words readable over any room.
        _fading(bare, _scrim(Alignment.topCenter, 150)),
        _fading(
          bare && !captioned,
          _scrim(Alignment.bottomCenter, 280),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
            child: _fading(bare, _header()),
          ),
        ),
        if (bare && widget.sharing)
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 0, 0),
              child: _eye(),
            ),
          ),
        if (notice != null)
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 84, 16, 0),
              child: Align(
                alignment: Alignment.topCenter,
                child: _noticeCard(notice),
              ),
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
                    if (captioned) _captionText(),
                    if (_typing && _sent.isNotEmpty) _sentText(),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      child:
                          _typing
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
            colors: [
              _shade.withValues(alpha: 0.72),
              _shade.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _fading(bool gone, Widget child) => IgnorePointer(
    ignoring: gone,
    child: AnimatedOpacity(
      opacity: gone ? 0 : 1,
      duration: const Duration(milliseconds: 260),
      child: child,
    ),
  );

  Widget _eye() => Icon(
    Icons.visibility_rounded,
    size: 16,
    color: Colors.white.withValues(alpha: 0.86),
    shadows: const [Shadow(color: Color(0xCC160F1F), blurRadius: 6)],
    semanticLabel: '${widget.character.name} can see you',
  );

  Widget _header() => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.character.name,
              style: AppTextStyles.headingLarge.copyWith(color: Colors.white),
            ),
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(right: 8),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color:
                        widget.online ? AppColors.success : AppColors.warning,
                  ),
                ),
                if (widget.sharing)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _eye(),
                  ),
                Flexible(
                  child: Text(
                    widget.status.isEmpty
                        ? _elapsed
                        : '${widget.status}   $_elapsed',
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

  Widget _noticeCard(CallNotice notice) => Material(
    color: _shade.withValues(alpha: 0.85),
    borderRadius: BorderRadius.circular(18),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.visibility_off_rounded,
            size: 18,
            color: Colors.white.withValues(alpha: 0.86),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              notice.text,
              style: AppTextStyles.label.copyWith(color: Colors.white),
            ),
          ),
          TextButton(
            onPressed: notice.onAction,
            child: Text(
              notice.action,
              style: AppTextStyles.label.copyWith(
                color: widget.character.accent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Dismiss',
            onPressed: () => setState(() => _waved = notice.text),
            icon: Icon(
              Icons.close_rounded,
              size: 18,
              color: Colors.white.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _sentText() => Align(
    alignment: Alignment.centerRight,
    child: Container(
      margin: const EdgeInsets.only(left: 48, bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        _sent,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: AppTextStyles.body.copyWith(color: _shade),
      ),
    ),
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
          color:
              widget.captionIsUser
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
      _round(Icons.keyboard_rounded, 'Type instead', () {
        setState(() => _typing = true);
        _focus.requestFocus();
      }),
      _round(
        widget.captionsOn
            ? Icons.closed_caption_rounded
            : Icons.closed_caption_disabled_rounded,
        widget.captionsOn ? 'Hide captions' : 'Show captions',
        () => _press(widget.onCaptions),
        lit: !widget.captionsOn,
      ),
      _round(
        Icons.call_end_rounded,
        'End call',
        widget.onEnd,
        fill: const Color(0xFFE5484D),
      ),
    ],
  );

  Widget _round(
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool lit = false,
    Color? fill,
  }) {
    return Tooltip(
      message: label,
      child: Material(
        color:
            fill ?? (lit ? Colors.white : Colors.white.withValues(alpha: 0.2)),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 56,
            height: 56,
            child: Icon(
              icon,
              size: 25,
              semanticLabel: label,
              color: lit && fill == null ? _shade : Colors.white,
            ),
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
      hintText:
          widget.online
              ? 'Message ${widget.character.name}'
              : 'Not connected yet',
      hintStyle: AppTextStyles.body.copyWith(
        color: Colors.white.withValues(alpha: 0.65),
      ),
      filled: true,
      fillColor: _shade.withValues(alpha: 0.85),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(28),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
      suffixIcon: IconButton(
        tooltip: 'Send',
        onPressed: _send,
        icon: Icon(Icons.send_rounded, color: widget.character.accent),
      ),
    ),
  );
}
