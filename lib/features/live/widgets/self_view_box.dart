import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';

/// Contents of the corner box during a call: your picture, or why there is
/// none. A label confirms when your face has been spotted.
class SelfViewBox extends StatelessWidget {
  const SelfViewBox({
    super.key,
    required this.preview,
    required this.error,
    required this.seesYou,
    required this.onRetry,
  });

  final Widget? preview;
  final String? error;
  final bool seesYou;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final small = AppTextStyles.caption.copyWith(color: Colors.white);
    if (preview == null && error != null) {
      return Semantics(
        button: true,
        child: InkWell(
          onTap: onRetry,
          child: Padding(
            padding: const EdgeInsets.all(8),
            // Shrinks to fit, for phones set to large text.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: 80,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.videocam_off_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$error. Tap to retry',
                      textAlign: TextAlign.center,
                      style: small,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    if (preview == null) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        preview!,
        Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            margin: const EdgeInsets.all(6),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xB3160F1F),
              borderRadius: BorderRadius.circular(10),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: seesYou ? AppColors.success : AppColors.warning,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(seesYou ? 'Sees you' : 'No face', style: small),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
