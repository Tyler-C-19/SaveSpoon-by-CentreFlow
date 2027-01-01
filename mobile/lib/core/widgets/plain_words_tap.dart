import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

// A link made of plain words: pressed, it lightens and nothing shows behind it.
class PlainWordsTap extends StatefulWidget {
  const PlainWordsTap({
    super.key,
    required this.onTap,
    this.lightened = false,
    required Widget this.child,
  }) : builder = null;

  // For a tap area holding more than the link, which lightens the link itself.
  const PlainWordsTap.builder({
    super.key,
    required this.onTap,
    required Widget Function(bool pressed) this.builder,
  }) : child = null,
       lightened = false;

  final VoidCallback? onTap;
  // Shows the link pressed while a larger tap area around it is.
  final bool lightened;
  final Widget? child;
  final Widget Function(bool pressed)? builder;

  @override
  State<PlainWordsTap> createState() => _PlainWordsTapState();
}

class _PlainWordsTapState extends State<PlainWordsTap> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.md),
      onTap: widget.onTap,
      onHighlightChanged: (pressed) => setState(() => _pressed = pressed),
      splashFactory: NoSplash.splashFactory,
      overlayColor: AppButtonStyles.plainWords.overlayColor,
      child:
          widget.builder?.call(_pressed) ??
          Opacity(
            opacity: _pressed || widget.lightened ? 0.55 : 1,
            child: widget.child,
          ),
    );
  }
}
