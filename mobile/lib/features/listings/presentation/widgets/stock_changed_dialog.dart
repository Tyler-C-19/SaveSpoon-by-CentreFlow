import 'package:flutter/material.dart';

import '../../../vendor_orders/presentation/widgets/vendor_layout.dart';
import '../../../../core/widgets/dialog_buttons.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';

// Asks whether to set the stock anyway after orders changed it while editing.
// True: set it to [wanted]. False or null: keep [current].
Future<bool?> askAboutStockChange(
  BuildContext context, {
  required String message,
  required int current,
  required int wanted,
}) {
  final reason = message.endsWith('.')
      ? message.substring(0, message.length - 1)
      : message;
  return showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      titlePadding: dialogTitlePadding(context),
      contentPadding: dialogContentPadding(context),
      title: const Text('Stock Changed'),
      content: ScrollEdgeFade(
        child: SingleChildScrollView(
          child: Text('$reason. Set it to $wanted anyway?'),
        ),
      ),
      actions: [
        ButtonPair(
          labels: ['Keep $current', 'Set to $wanted'],
          main: FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Set to $wanted', textAlign: TextAlign.center),
          ),
          other: OutlinedButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('Keep $current', textAlign: TextAlign.center),
          ),
        ),
      ],
    ),
  );
}
