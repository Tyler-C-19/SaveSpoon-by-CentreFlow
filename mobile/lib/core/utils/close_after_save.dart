import 'package:flutter/material.dart';

// Closes a page once its save has finished, unless the user left it while
// waiting: closing again would take away the page behind it.
void closeAfterSave<T>(BuildContext context, [T? result]) {
  if (!context.mounted) return;
  if (ModalRoute.of(context)?.isCurrent ?? false) {
    Navigator.of(context).pop(result);
  }
}
