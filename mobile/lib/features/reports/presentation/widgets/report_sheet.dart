import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/first_line_icon.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/sheet_heading.dart';
import '../../data/report_repository.dart';
import '../../domain/report_options.dart';

const String reportSendFailed = "Couldn't send your report. Please try again.";

// Opens the report sheet above the page and the tab bar. [types] with more
// than one entry lets the reporter choose (e.g. the food or the stall, from
// Order Details). A listing, photo or stall is named by [listingId] or the
// customer's [orderId]; a customer by the vendor's [orderId]. [subject] is a
// line saying what is being reported. On success, or when it was already
// reported, the sheet closes and the server's message shows as a snackbar
// for [reportSentDuration], or until the reporting screen is left.
Future<void> showReportSheet(
  BuildContext context, {
  required List<ReportType> types,
  String? listingId,
  String? orderId,
  String? subject,
}) async {
  // Nothing is focused while the sheet is open, so closing it can't bring
  // the keyboard back for a field on the page.
  FocusManager.instance.primaryFocus?.unfocus();
  final messenger = ScaffoldMessenger.of(context);
  final route = ModalRoute.of(context);
  final message = await showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => ReportSheet(
      types: types,
      listingId: listingId,
      orderId: orderId,
      subject: subject,
      repository: context.read<ReportRepository>(),
    ),
  );
  FocusManager.instance.primaryFocus?.unfocus();
  if (message == null) return;
  messenger.hideCurrentSnackBar();
  var open = true;
  late final ScaffoldFeatureController<SnackBar, SnackBarClosedReason> shown;
  shown = messenger.showSnackBar(
    SnackBar(
      content: _ReportSent(
        message: message,
        route: route,
        close: () {
          if (!open) return;
          open = false;
          shown.close();
        },
      ),
      duration: reportSentDuration,
      persist: false,
    ),
  );
  shown.closed.whenComplete(() => open = false);
}

const Duration reportSentDuration = Duration(seconds: 4);

// The message closes when its time is up, or as soon as [route] is popped or
// another page is pushed over it, so it never shows on another page.
class _ReportSent extends StatefulWidget {
  const _ReportSent({
    required this.message,
    required this.route,
    required this.close,
  });

  final String message;
  final ModalRoute<dynamic>? route;
  final VoidCallback close;

  @override
  State<_ReportSent> createState() => _ReportSentState();
}

class _ReportSentState extends State<_ReportSent> {
  late final Timer _timer = Timer(reportSentDuration, widget.close);

  @override
  void initState() {
    super.initState();
    _timer;
    widget.route?.animation?.addStatusListener(_onPage);
    widget.route?.secondaryAnimation?.addStatusListener(_onPageCovered);
  }

  void _onPage(AnimationStatus status) {
    if (status == AnimationStatus.reverse || status.isDismissed) {
      widget.close();
    }
  }

  void _onPageCovered(AnimationStatus status) {
    if (status.isForwardOrCompleted) widget.close();
  }

  @override
  void dispose() {
    _timer.cancel();
    widget.route?.animation?.removeStatusListener(_onPage);
    widget.route?.secondaryAnimation?.removeStatusListener(_onPageCovered);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(widget.message);
}

class ReportSheet extends StatefulWidget {
  const ReportSheet({
    super.key,
    required this.types,
    required this.repository,
    this.listingId,
    this.orderId,
    this.subject,
  }) : assert(types.length > 0);

  final List<ReportType> types;
  final ReportRepository repository;
  final String? listingId;
  final String? orderId;
  final String? subject;

  @override
  State<ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<ReportSheet> {
  late ReportType _type = widget.types.first;
  ReportReason? _reason;
  final TextEditingController _details = TextEditingController();
  bool _sending = false;
  String? _error;
  // Set after a 429: nothing more can be sent today.
  bool _limited = false;
  // Report Customer: the customer's full name, once it arrives.
  String? _customerName;

  @override
  void initState() {
    super.initState();
    final orderId = widget.orderId;
    if (widget.types.contains(ReportType.user) && orderId != null) {
      _loadCustomerName(orderId);
    }
  }

  // The first name from the order page shows until this arrives; if it
  // fails, it stays.
  Future<void> _loadCustomerName(String orderId) async {
    try {
      final name = await widget.repository.customerName(orderId);
      if (mounted && name != null && name.trim().isNotEmpty) {
        setState(() => _customerName = name.trim());
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  bool get _detailsMissing =>
      (_reason?.needsDetails ?? false) && _details.text.trim().isEmpty;

  bool get _canSend =>
      !_sending && !_limited && _reason != null && !_detailsMissing;

  void _chooseType(ReportType type) {
    if (type == _type) return;
    setState(() {
      _type = type;
      _reason = null;
      _error = null;
    });
  }

  Future<void> _send() async {
    final reason = _reason;
    if (reason == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final message = await widget.repository.send(
        type: _type,
        reason: reason,
        listingId: widget.listingId,
        orderId: widget.orderId,
        details: _details.text,
      );
      if (mounted) Navigator.pop(context, message);
    } on ApiException catch (err) {
      if (!mounted) return;
      if (err.code == ReportCodes.alreadyReported) {
        Navigator.pop(context, err.message);
        return;
      }
      setState(() {
        _sending = false;
        _limited = err.code == ReportCodes.limit;
        _error = err.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = reportSendFailed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: AppColors.textMuted,
    );
    final small = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );
    final subject = _customerName ?? widget.subject;
    final error = _error;
    final reason = _reason;
    final needsDetails = reason?.needsDetails ?? false;
    final title = SheetHeading(
      _type.title,
      key: const ValueKey('report-title'),
      padding: EdgeInsets.zero,
    );
    // At large text with the keyboard open there is little room left, so the
    // title scrolls away with the form.
    final titleScrolls =
        LargeText.isLarge(context) &&
        MediaQuery.viewInsetsOf(context).bottom > 0;

    return Padding(
      // Keeps the details box and Send above the keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      // The form scrolls; the error and Send Report stay pinned under it.
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The heading stays pinned while the rest scrolls under it.
          if (!titleScrolls)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: title,
            ),
          Flexible(
            child: ScrollEdgeFade(
              child: SingleChildScrollView(
                key: const ValueKey('report-sheet'),
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  0,
                  AppSpacing.lg,
                  AppSpacing.md,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (titleScrolls) title,
                    if (subject != null && subject.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        subject,
                        key: const ValueKey('report-subject'),
                        style: muted,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      key: const ValueKey('report-anonymous'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FirstLineIcon(
                          Icons.privacy_tip_outlined,
                          size: 18,
                          color: AppColors.textMuted,
                          style: small,
                        ),
                        SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
                        Expanded(
                          child: Text(_anonymousNote(_type), style: small),
                        ),
                      ],
                    ),
                    if (widget.types.length > 1) ...[
                      const SizedBox(height: AppSpacing.md),
                      SegmentedButton<ReportType>(
                        key: const ValueKey('report-type'),
                        showSelectedIcon: false,
                        segments: [
                          for (final type in widget.types)
                            ButtonSegment(
                              value: type,
                              label: Text(_typeChoice(type)),
                            ),
                        ],
                        selected: {_type},
                        onSelectionChanged: _sending
                            ? null
                            : (selection) => _chooseType(selection.first),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    Text(_type.question, style: theme.textTheme.titleSmall),
                    const SizedBox(height: AppSpacing.xs),
                    RadioGroup<String>(
                      groupValue: reason?.code,
                      onChanged: (code) {
                        if (_sending || code == null) return;
                        setState(() {
                          _reason = _type.reasons.firstWhere(
                            (r) => r.code == code,
                          );
                          if (!_limited) _error = null;
                        });
                      },
                      child: Column(
                        children: [
                          for (final option in _type.reasons)
                            _ReasonRow(
                              key: ValueKey('report-reason-${option.code}'),
                              code: option.code,
                              label: option.label,
                              onTap: _sending
                                  ? null
                                  : () => setState(() {
                                      _reason = option;
                                      if (!_limited) _error = null;
                                    }),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextField(
                      key: const ValueKey('report-details'),
                      controller: _details,
                      enabled: !_sending,
                      minLines: 2,
                      maxLines: 5,
                      maxLength: ReportLimits.detailsMax,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) => setState(() {}),
                      onTapOutside: (_) =>
                          FocusManager.instance.primaryFocus?.unfocus(),
                      decoration: InputDecoration(
                        // Required / Optional sit under the field, so a short
                        // label never loses them at large text.
                        labelText: needsDetails ? 'What happened?' : 'Details',
                        helperText: needsDetails ? 'Required' : 'Optional',
                        helperMaxLines: 2,
                        alignLabelWithHint: true,
                        // A thin outline so the box stands out from the sheet.
                        enabledBorder: _outline(
                          theme.colorScheme.outlineVariant,
                        ),
                        disabledBorder: _outline(
                          theme.colorScheme.outlineVariant,
                        ),
                        focusedBorder: _outline(theme.colorScheme.primary, 1.5),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (error != null) ...[
                  Text(
                    error,
                    key: const ValueKey('report-error'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                FilledButton(
                  key: const ValueKey('report-send'),
                  onPressed: _canSend ? _send : null,
                  child: _sending
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Send Report'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static OutlineInputBorder _outline(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        borderSide: BorderSide(color: color, width: width),
      );

  // Who is reported is never told who sent it; only admins see reports.
  String _anonymousNote(ReportType type) =>
      'Reports are anonymous: '
      '${type == ReportType.user ? 'the customer' : 'the stall'} '
      "won't be told who sent it. Only SaveSpoon admins can see reports.";

  String _typeChoice(ReportType type) => switch (type) {
    ReportType.listing => 'The Food',
    ReportType.listingPhoto => 'The Photo',
    ReportType.vendor => 'The Stall',
    ReportType.user => 'The Customer',
  };
}

// A reason with its radio circle, which grows with the text and sits level
// with the first line when the words wrap. The whole row picks it.
class _ReasonRow extends StatelessWidget {
  const _ReasonRow({
    super.key,
    required this.code,
    required this.label,
    required this.onTap,
  });

  final String code;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyLarge;
    final line = FirstLineIcon.lineHeight(context, style);
    final scale = LargeText.iconScale(context);
    final radio = 40 * scale;
    final height = math.max(line, radio);
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: radio,
                  height: height,
                  child: Center(
                    child: Transform.scale(
                      scale: scale,
                      child: Radio<String>(
                        value: code,
                        enabled: onTap != null,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ),
                ),
                SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(top: (height - line) / 2),
                    child: Text(label, style: style),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
