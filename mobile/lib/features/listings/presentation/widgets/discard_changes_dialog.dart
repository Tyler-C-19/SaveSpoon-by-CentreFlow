import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../vendor_orders/presentation/widgets/vendor_layout.dart';
import '../../../../core/widgets/dialog_buttons.dart';

// Asks before unsaved edits are thrown away. True means discard.
Future<bool> confirmDiscardChanges(
  BuildContext context, {
  String message = "Your changes haven't been saved.",
  Key? discardKey,
}) async {
  final discard = await showDialog<bool>(
    context: context,
    builder: (context) {
      return AlertDialog(
        titlePadding: dialogTitlePadding(context),
        contentPadding: dialogContentPadding(context),
        title: const Text('Discard Changes?'),
        content: ScrollEdgeFade(
          child: SingleChildScrollView(child: Text(message)),
        ),
        actions: [
          ButtonPair(
            labels: const ['Discard', 'Keep Editing'],
            main: FilledButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Keep Editing', textAlign: TextAlign.center),
            ),
            other: OutlinedButton(
              key: discardKey,
              style: AppButtonStyles.danger(context),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Discard', textAlign: TextAlign.center),
            ),
          ),
        ],
      );
    },
  );
  return discard == true;
}
