import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/large_text.dart';
import 'dialog_buttons.dart';

// Icons without a set size grow with the text; button icons grow less, so a
// button's label keeps most of the room.
class ScaledIcons extends StatelessWidget {
  const ScaledIcons({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final icon = LargeText.icon(context, 24);
    final button = WidgetStatePropertyAll(LargeText.buttonIcon(context));
    ButtonStyle withIcon(ButtonStyle? style) =>
        (style ?? const ButtonStyle()).copyWith(iconSize: button);
    return Theme(
      data: theme.copyWith(
        iconTheme: theme.iconTheme.copyWith(size: icon),
        filledButtonTheme: FilledButtonThemeData(
          style: withIcon(theme.filledButtonTheme.style),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: withIcon(theme.outlinedButtonTheme.style),
        ),
        textButtonTheme: TextButtonThemeData(
          style: withIcon(theme.textButtonTheme.style),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: withIcon(theme.elevatedButtonTheme.style),
        ),
        dialogTheme: theme.dialogTheme.copyWith(
          insetPadding: EdgeInsets.symmetric(
            horizontal: DialogButtons.sideInset(context),
            vertical: 24,
          ),
          actionsPadding: EdgeInsets.fromLTRB(
            dialogSide(context),
            AppSpacing.md,
            dialogSide(context),
            AppSpacing.lg,
          ),
        ),
        chipTheme: theme.chipTheme.copyWith(
          iconTheme: (theme.chipTheme.iconTheme ?? const IconThemeData())
              .copyWith(size: LargeText.buttonIcon(context)),
        ),
      ),
      child: child,
    );
  }
}
