import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/failure_snack_bar.dart';
import '../../data/profile_repository.dart';
import '../../../../core/widgets/dialog_buttons.dart';
import 'dialog_body.dart';

// Warns that a new pickup location also applies to every listing.
Future<bool> confirmLocationChange(BuildContext context) async {
  final int count;
  try {
    count = (await context.read<ProfileRepository>().summary()).listingCount;
  } on ApiException catch (e) {
    if (context.mounted) {
      showFailureSnackBar(
        context,
        what: "Couldn't check your listings.",
        reason: e.message,
      );
    }
    return false;
  }
  if (count == 0) return true;
  if (!context.mounted) return false;

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      titlePadding: dialogTitlePadding(context),
      contentPadding: dialogContentPadding(context),
      title: const DialogTitle('Change Pickup Location?'),
      content: DialogBody(
        child: Text(
          'This changes the pickup location on all $count of your '
          'listing${count == 1 ? '' : 's'}.',
        ),
      ),
      actions: dialogActions(
        context,
        secondary: TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel', textAlign: TextAlign.center),
        ),
        primary: FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Change Location', textAlign: TextAlign.center),
        ),
      ),
    ),
  );
  return confirmed ?? false;
}
