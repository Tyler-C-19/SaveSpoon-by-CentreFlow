import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/widgets/page_app_bar.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../data/card_payments.dart';
import '../widgets/payment_settings_section.dart';

// My Profile > Payment as its own page (like Notification
// Settings): which method checkout starts on and the saved cards. Changes
// save as they are made, so there is no Save button.
class PaymentSettingsPage extends StatefulWidget {
  const PaymentSettingsPage({super.key});

  @override
  State<PaymentSettingsPage> createState() => _PaymentSettingsPageState();
}

class _PaymentSettingsPageState extends State<PaymentSettingsPage> {
  int _reloads = 0;

  @override
  Widget build(BuildContext context) {
    final payments = context.read<CardPayments>();
    return Scaffold(
      appBar: pageAppBar(context, title: 'Payment'),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: () async => setState(() => _reloads++),
          child: ScrollEdgeFade(
            child: ListView(
              key: const ValueKey('payment-settings-page'),
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                PaymentSettingsSection(
                  payments: payments,
                  reloads: _reloads,
                  showTitle: false,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
