import 'package:flutter/material.dart';

import '../network/api_client.dart';
import '../theme/app_theme.dart';
import '../utils/large_text.dart';
import 'info_box.dart';
import 'first_line_icon.dart';

class ErrorText extends StatelessWidget {
  const ErrorText(this.message, {super.key});

  final String? message;

  @override
  Widget build(BuildContext context) {
    if (message == null) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final serverDown = ServerMessages.all.contains(message);
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.all(InfoBox.padding),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FirstLineIcon(
            serverDown ? Icons.power_off_outlined : Icons.error_outline,
            color: colors.onErrorContainer,
          ),
          SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
          Expanded(
            child: Text(
              message!,
              style: TextStyle(color: colors.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}
