import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../profile/presentation/widgets/profile_heading.dart';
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
      appBar: AppBar(),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: () async => setState(() => _reloads++),
          child: ListView(
            key: const ValueKey('payment-settings-page'),
            padding: const EdgeInsets.all(AppSpacing.lg),
            children: [
              const ProfileHeading(
                title: 'Payment',
                caption:
                    'Choose how checkout starts and manage your saved cards.',
              ),
              const SizedBox(height: AppSpacing.lg),
              PaymentSettingsSection(
                payments: payments,
                reloads: _reloads,
                showTitle: false,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
