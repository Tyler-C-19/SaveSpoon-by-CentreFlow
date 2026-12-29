import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';

// An (i) that opens a small bubble with [message] just above it. Unlike a
// Tooltip, the bubble sits over the whole app, nav bar included, and is only as
// wide as its words (at most [maxWidth]). A tap anywhere, or a few seconds,
// closes it.
class InfoBubble extends StatefulWidget {
  const InfoBubble({
    super.key,
    required this.message,
    this.maxWidth = 240,
    this.showFor = const Duration(seconds: 4),
    this.iconSize = 18,
    this.child,
  });

  final String message;
  final double maxWidth;
  final Duration showFor;
  final double iconSize;
  // What is tapped; the (i) when null.
  final Widget? child;

  @override
  State<InfoBubble> createState() => _InfoBubbleState();
}

class _InfoBubbleState extends State<InfoBubble> {
  OverlayEntry? _entry;
  Timer? _timer;

  void _close() {
    _timer?.cancel();
    _timer = null;
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
  }

  void _open() {
    if (_entry != null) {
      _close();
      return;
    }
    final overlay = Overlay.of(context, rootOverlay: true);
    final box = context.findRenderObject()! as RenderBox;
    final overlayBox = overlay.context.findRenderObject()! as RenderBox;
    final anchor = box.localToGlobal(
      box.size.topCenter(Offset.zero),
      ancestor: overlayBox,
    );
    final screen = overlayBox.size;
    _entry = OverlayEntry(
      builder: (context) {
        final theme = Theme.of(context);
        final width = widget.maxWidth.clamp(0.0, screen.width - 32);
        // Centred on the (i), kept 16 px inside the screen.
        final left = (anchor.dx - width / 2).clamp(
          16.0,
          screen.width - 16 - width,
        );
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _close,
              ),
            ),
            Positioned(
              left: left,
              width: width,
              bottom: screen.height - anchor.dy + 4,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Material(
                  key: const ValueKey('info-bubble'),
                  color: theme.colorScheme.inverseSurface,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  elevation: 4,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs + 2,
                    ),
                    child: Text(
                      widget.message,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onInverseSurface,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    overlay.insert(_entry!);
    _timer = Timer(widget.showFor, _close);
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.message,
    child: InkResponse(
      onTap: _open,
      radius: 20,
      child:
          widget.child ??
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Icon(
                  Icons.info_outline,
                  size: widget.iconSize,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          ),
    ),
  );
}
