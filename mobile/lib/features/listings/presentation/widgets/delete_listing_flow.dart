import 'package:flutter/material.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/failure_snack_bar.dart';
import '../../../../core/widgets/info_box.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../data/listing_repository.dart';
import '../../domain/listing.dart';
import '../../../vendor_orders/presentation/widgets/vendor_layout.dart';
import '../../../../core/widgets/dialog_buttons.dart';

// Blocked while the listing has active orders; otherwise one warning, then a
// permanent delete. Returns true once the listing is gone.
Future<bool> runDeleteListingFlow(
  BuildContext context, {
  required ListingRepository repository,
  required Listing listing,
  required int activeOrders,
}) async {
  if (activeOrders > 0) {
    await _showBlocked(context, listing, activeOrders);
    return false;
  }
  if (!await _confirm(context, listing) || !context.mounted) return false;

  try {
    await repository.delete(listing.id);
    return true;
  } on ApiException catch (e) {
    if (!context.mounted) return false;
    if (e.code == 'ACTIVE_ORDERS') {
      try {
        final own = await repository.fetchMineOne(listing.id);
        if (context.mounted) {
          await _showBlocked(
            context,
            own.listing,
            own.activeOrderCount,
            unpaid: own.unpaidOrderCount,
          );
        }
        return false;
      } on ApiException {
        // Falls through to the server's own message.
      }
    }
    if (context.mounted) {
      showFailureSnackBar(
        context,
        what: "Couldn't delete ${listing.title}.",
        reason: e.message,
      );
    }
    return false;
  }
}

Future<void> _showBlocked(
  BuildContext context,
  Listing listing,
  int count, {
  int unpaid = 0,
}) {
  final end = keepTogether(
    MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(listing.pickupEnd)),
  );
  final placed = count - unpaid;
  final orders = placed == 1 ? '1 active order' : '$placed active orders';
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      titlePadding: dialogTitlePadding(context),
      contentPadding: dialogContentPadding(context),
      title: const Text("Can't Delete Yet"),
      content: ScrollEdgeFade(
        child: SingleChildScrollView(
          child: Text(
            placed > 0
                ? 'You have $orders for ${listing.title}. '
                      'You can delete it after pickup ends at $end.'
                : 'A customer is paying for ${listing.title}. '
                      'Try again in a few minutes.',
          ),
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: AppColors.primaryOnTint,
            minimumSize: const Size(48, 48),
          ).merge(AppButtonStyles.popupText),
          onPressed: () => Navigator.pop(context),
          child: const Text('OK', textAlign: TextAlign.center),
        ),
      ],
    ),
  );
}

Future<bool> _confirm(BuildContext context, Listing listing) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      titlePadding: dialogTitlePadding(context),
      contentPadding: dialogContentPadding(context),
      title: const Text('Delete This Listing?'),
      content: ScrollEdgeFade(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Customers will no longer be able to see or order '
                '${listing.title}.',
              ),
              const SizedBox(height: AppSpacing.sm),
              // Where the kept sales show, and that the same name picks them
              // up again.
              Text(
                'Its sales stay in your Sales History. If you list '
                '${listing.title} again later, they count towards it.',
                key: const ValueKey('delete-sales-kept'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              InfoBox(
                icon: Icons.error_outline,
                tone: InfoTone.danger,
                child: Text(
                  "Deletion is permanent and can't be undone.",
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        ButtonPair(
          labels: const ['Cancel', 'Delete Listing'],
          main: FilledButton(
            key: const ValueKey('delete-confirm'),
            style: AppButtonStyles.dangerFilled(context),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete Listing', textAlign: TextAlign.center),
          ),
          other: TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel', textAlign: TextAlign.center),
          ),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
