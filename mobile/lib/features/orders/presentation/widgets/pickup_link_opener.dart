import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/dialog_buttons.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../vendor_orders/data/vendor_order_repository.dart';
import '../../domain/pickup_links.dart';

// Opens a pickup QR scanned with the phone's own camera: the order for its
// stall, or a short message for everyone else. Signed out ([role] is null),
// the link waits for the sign-in.
class PickupLinkOpener extends StatefulWidget {
  const PickupLinkOpener({super.key, this.role, required this.child});

  final String? role;
  final Widget child;

  @override
  State<PickupLinkOpener> createState() => _PickupLinkOpenerState();
}

class _PickupLinkOpenerState extends State<PickupLinkOpener> {
  PickupLinks? _links;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final links = context.read<PickupLinks?>();
    if (links == _links) return;
    _links?.removeListener(_openPending);
    _links = links?..addListener(_openPending);
    _openPending();
  }

  void _openPending() {
    if (_links?.pending == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _links?.pending == null) return;
      switch (widget.role) {
        case null:
          _askToLogIn();
        case 'vendor':
          _openOrder(_links!.take()!);
        default:
          _links!.take();
          _say(
            'Show This to the Stall',
            'The stall scans your pickup QR when you collect your food.',
          );
      }
    });
  }

  void _askToLogIn() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Log in to open this pickup QR.')),
      );
  }

  Future<void> _openOrder(String code) async {
    final repository = VendorOrderRepository.of(context);
    try {
      final orderId = await repository.findByCode(code);
      if (mounted) context.push<void>(AppRoutes.vendorOrderFor(orderId));
    } on ApiException catch (e) {
      if (mounted) _say("Couldn't Open the Order", e.message);
    }
  }

  void _say(String title, String message) => showDialog<void>(
    context: context,
    useRootNavigator: true,
    builder: (dialog) => AlertDialog(
      titlePadding: dialogTitlePadding(context),
      contentPadding: dialogContentPadding(context),
      title: Text(title),
      content: ScrollEdgeFade(
        child: SingleChildScrollView(child: Text(message)),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: AppColors.primaryOnTint,
            minimumSize: const Size(48, 48),
          ).merge(AppButtonStyles.popupText),
          onPressed: () => Navigator.of(dialog).pop(),
          child: const Text('OK'),
        ),
      ],
    ),
  );

  @override
  void dispose() {
    _links?.removeListener(_openPending);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
