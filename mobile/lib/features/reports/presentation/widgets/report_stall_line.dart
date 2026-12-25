import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/report_options.dart';
import 'report_sheet.dart';

// The quiet line at the bottom of a stall's pane: a thin divider, then
// "Something wrong with this stall? Report it", where only "Report it" opens
// the Report Stall sheet. It wraps on narrow screens and large text, and the
// link keeps a 48 px tap target.
class ReportStallLine extends StatelessWidget {
  const ReportStallLine({
    super.key,
    required this.listingId,
    this.stallName,
    this.linkKey,
  });

  // The stall is found from one of its listings (customers never get vendor
  // IDs).
  final String listingId;
  final String? stallName;
  final Key? linkKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(height: AppSpacing.lg, color: theme.colorScheme.outlineVariant),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('Something wrong with this stall?', style: muted),
            TextButton(
              key: linkKey,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                tapTargetSize: MaterialTapTargetSize.padded,
                textStyle: muted?.copyWith(
                  fontWeight: FontWeight.w700,
                  decoration: TextDecoration.underline,
                ),
              ),
              onPressed: () => showReportSheet(
                context,
                types: const [ReportType.vendor],
                listingId: listingId,
                subject: reportSubject(null, stallName),
              ),
              child: const Text('Report it', textAlign: TextAlign.center),
            ),
          ],
        ),
      ],
    );
  }
}
