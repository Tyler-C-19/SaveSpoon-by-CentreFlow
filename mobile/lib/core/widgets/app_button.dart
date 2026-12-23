import 'package:flutter/material.dart';

import 'dialog_buttons.dart';

class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: isLoading ? null : onPressed,
      child: isLoading
          ? const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            )
          : Text(label, textAlign: TextAlign.center),
    );
  }
}

// A dialog's two buttons, laid out by [DialogButtons].
List<Widget> dialogActions(
  BuildContext context, {
  required Widget secondary,
  required Widget primary,
}) => [
  DialogButtons(mainFirst: [primary, secondary]),
];
