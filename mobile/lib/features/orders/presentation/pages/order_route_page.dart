import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/load_error.dart';
import '../../data/order_repository.dart';
import '../../domain/order.dart';
import '../../domain/order_bundle.dart';
import 'bundle_details_page.dart';
import 'order_details_page.dart';

// Opens an order from a link (a notification, Order Placed, the pickup QR):
// the bundle page when the order shares its checkout with other items from
// the same stall, otherwise the order's own details.
class OrderRoutePage extends StatefulWidget {
  const OrderRoutePage({super.key, required this.orderId, this.initial});

  final String orderId;
  final Object? initial;

  @override
  State<OrderRoutePage> createState() => _OrderRoutePageState();
}

class _OrderRoutePageState extends State<OrderRoutePage> {
  late OrderBundle? _bundle = switch (widget.initial) {
    final OrderBundle bundle => bundle,
    final Order order when order.checkoutId == null => OrderBundle.single(
      order,
    ),
    _ => null,
  };
  bool _failed = false;
  // Why the order couldn't be found when the server didn't answer: shown
  // here with Try Again, rather than waiting again on the order's own page.
  String? _error;

  @override
  void initState() {
    super.initState();
    if (_bundle == null) _find();
  }

  Future<void> _find() async {
    try {
      final bundle = await context.read<OrderRepository>().fetchBundle(
        widget.orderId,
      );
      if (mounted) setState(() => _bundle = bundle);
    } on ApiException catch (e) {
      if (!mounted) return;
      // A missing order: its own page says so. Anything else is shown here.
      setState(() {
        if (e.statusCode == 404) {
          _failed = true;
        } else {
          _error = e.message;
        }
      });
    }
  }

  void _retry() {
    setState(() => _error = null);
    _find();
  }

  @override
  Widget build(BuildContext context) {
    final bundle = _bundle;
    final initial = widget.initial;
    if (bundle != null && bundle.isBundle) {
      return BundleDetailsPage(orderId: widget.orderId, initial: bundle);
    }
    if (bundle != null || _failed) {
      return OrderDetailsPage(
        orderId: widget.orderId,
        initial: initial is Order ? initial : bundle?.first,
      );
    }
    final error = _error;
    return Scaffold(
      appBar: AppBar(title: const Text('Order Details')),
      body: Center(
        child: error == null
            ? const CircularProgressIndicator()
            : SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: LoadError(
                  key: const ValueKey('order-route-load-error'),
                  title: "Couldn't load this order",
                  message: error,
                  onRetry: _retry,
                ),
              ),
      ),
    );
  }
}
