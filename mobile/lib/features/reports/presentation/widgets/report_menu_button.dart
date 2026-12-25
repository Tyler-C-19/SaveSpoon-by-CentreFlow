import 'package:flutter/material.dart';

import '../../../../core/utils/large_text.dart';
import '../../domain/report_options.dart';
import 'report_sheet.dart';

// The app bar's ⋮ menu with a Report entry for each of [types] (e.g. Report
// Listing and Report Photo on Food Details). Each opens the report sheet for
// that one type.
class ReportMenuButton extends StatelessWidget {
  const ReportMenuButton({
    super.key,
    required this.types,
    this.listingId,
    this.orderId,
    this.subject,
  });

  final List<ReportType> types;
  final String? listingId;
  final String? orderId;
  final String? subject;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<ReportType>(
      key: const ValueKey('report-menu'),
      tooltip: 'More options',
      iconSize: LargeText.icon(context, 24),
      onSelected: (type) => showReportSheet(
        context,
        types: [type],
        listingId: listingId,
        orderId: orderId,
        subject: subject,
      ),
      itemBuilder: (context) => [
        for (final type in types)
          PopupMenuItem(
            key: ValueKey('report-menu-${type.apiName}'),
            value: type,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.outlined_flag, size: LargeText.icon(context, 20)),
                SizedBox(width: LargeText.gap(context, 12)),
                Flexible(child: Text(type.title)),
              ],
            ),
          ),
      ],
    );
  }
}
