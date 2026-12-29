import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';

class AddListingButton extends StatefulWidget {
  const AddListingButton({
    super.key,
    required this.onPressed,
    this.iconOnly = false,
  });

  static const String label = 'Add Listing';

  final VoidCallback onPressed;
  // Just the plus, with the label as its tooltip, when the heading needs the
  // room.
  final bool iconOnly;

  @override
  State<AddListingButton> createState() => _AddListingButtonState();
}

class _AddListingButtonState extends State<AddListingButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 120),
    reverseDuration: const Duration(milliseconds: 180),
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _press,
    curve: Curves.easeOut,
  );
  late final Animation<double> _scale = Tween<double>(
    begin: 1,
    end: 0.9,
  ).animate(_curve);
  late final Animation<double> _turn = Tween<double>(
    begin: 0,
    end: 0.25,
  ).animate(_curve);

  bool _opening = false;

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_opening) return;
    _opening = true;
    if (!MediaQuery.disableAnimationsOf(context)) await _press.forward();
    if (!mounted) return;
    widget.onPressed();
    await _press.reverse();
    _opening = false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Listener(
      onPointerDown: (_) {
        if (!_opening && !MediaQuery.disableAnimationsOf(context)) {
          _press.forward();
        }
      },
      onPointerUp: (_) {
        if (!_opening) _press.reverse();
      },
      onPointerCancel: (_) {
        if (!_opening) _press.reverse();
      },
      child: ScaleTransition(
        scale: _scale,
        child: AnimatedBuilder(
          animation: _curve,
          builder: (context, _) {
            final background = colors.primaryContainer.withValues(
              alpha: _curve.value,
            );
            final icon = RotationTransition(
              turns: _turn,
              child: const Icon(Icons.add),
            );
            if (widget.iconOnly) {
              return IconButton.outlined(
                key: const ValueKey('add-listing-icon'),
                tooltip: AddListingButton.label,
                onPressed: _open,
                style: IconButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: colors.primary,
                  backgroundColor: background,
                ),
                icon: icon,
              );
            }
            return OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                foregroundColor: colors.primary,
                backgroundColor: background,
              ),
              onPressed: _open,
              icon: LargeText.buttonLead(context, icon),
              label: const Text(
                AddListingButton.label,
                textAlign: TextAlign.center,
              ),
            );
          },
        ),
      ),
    );
  }
}
