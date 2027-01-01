import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/error_text.dart';
import '../../../../core/widgets/failure_snack_bar.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/switch_row.dart';
import '../../data/listing_repository.dart';
import '../../domain/listing.dart';
import '../../domain/listing_validators.dart';
import '../../domain/pickup_times.dart';
import '../../../sales/domain/sales_summary.dart';
import '../widgets/discard_changes_dialog.dart';
import '../widgets/icon_text_field.dart';
import '../widgets/listing_image.dart';
import '../widgets/pickup_day_choice.dart';
import '../widgets/repeat_settings.dart';
import '../widgets/size_fade.dart';
import '../../../vendor_orders/presentation/widgets/vendor_layout.dart';
import 'add_listing_page.dart' show TimePicker;

Future<TimeOfDay?> _materialTimePicker(
  BuildContext context,
  TimeOfDay initial,
) => showTimePicker(context: context, initialTime: initial);

DateTime _systemNow() => DateTime.now();

// About how many the item sells per round: its earlier rounds in the last 30
// days plus the round that just ended. Null when it hasn't sold before.
int? usualStock(Listing listing, PreviouslySold previous) {
  final offered = listing.soldCount + listing.quantityAvailable;
  final rounds = previous.rounds + (offered > 0 ? 1 : 0);
  if (rounds == 0) return null;
  final sold = previous.averageSold * previous.rounds + listing.soldCount;
  if (sold <= 0) return null;
  return (sold / rounds).round().clamp(1, 999);
}

// The message once a listing is relisted.
String relistedMessage(Listing listing) => listing.isPaused
    ? '${listing.title} is relisted but turned off.'
    : '${listing.title} is back on sale.';

// Puts an ended listing back on sale with new stock and pickup times.
class RelistPage extends StatefulWidget {
  const RelistPage({
    super.key,
    required this.listing,
    this.timePicker = _materialTimePicker,
    this.now = _systemNow,
  });

  final Listing listing;
  final TimePicker timePicker;
  final DateTime Function() now;

  @override
  State<RelistPage> createState() => _RelistPageState();
}

class _RelistPageState extends State<RelistPage> {
  final _formKey = GlobalKey<FormState>();
  final _stock = TextEditingController();
  late final RepeatDraft _repeat = RepeatDraft(widget.listing.repeat);
  late PickupDay _day;
  late TimeOfDay _start;
  late TimeOfDay _end;
  late final PickupDay _firstDay;
  late final TimeOfDay _firstStart;
  late final TimeOfDay _firstEnd;
  String? _timeError;
  String? _error;
  bool _submitted = false;
  bool _isSaving = false;
  bool _shown = true;
  int? _usual;

  Future<void> _loadUsual() async {
    final repository = context.read<ListingRepository?>();
    if (repository == null) return;
    try {
      final previous = await repository.fetchPreviouslySold(widget.listing.id);
      if (mounted) {
        setState(() => _usual = usualStock(widget.listing, previous));
      }
    } on ApiException {
      return;
    }
  }

  @override
  void initState() {
    super.initState();
    _loadUsual();
    final now = widget.now();
    _day = PickupTimes.defaultDay(now);
    final start = PickupTimes.defaultStartOn(_day, now);
    _start = TimeOfDay.fromDateTime(start);
    _end = TimeOfDay.fromDateTime(PickupTimes.defaultEnd(start));
    _firstDay = _day;
    _firstStart = _start;
    _firstEnd = _end;
    _stock.addListener(_edited);
    _repeat.stock.addListener(_edited);
  }

  void _edited() => setState(() {});

  bool get _dirty =>
      _stock.text.trim().isNotEmpty ||
      _day != _firstDay ||
      _start != _firstStart ||
      _end != _firstEnd ||
      !_shown ||
      _repeat.on != (widget.listing.repeat != null) ||
      (_repeat.on && _repeat.changedFrom(widget.listing.repeat));

  // Back asks first while there are changes that would be lost.
  Future<void> _back() async {
    final navigator = Navigator.of(context);
    final discard = await confirmDiscardChanges(
      context,
      message: "This item won't be relisted.",
    );
    if (discard && mounted) navigator.pop();
  }

  @override
  void dispose() {
    _stock.dispose();
    _repeat.dispose();
    super.dispose();
  }

  DateTime _at(TimeOfDay time) {
    final day = PickupTimes.dateOf(_day, widget.now());
    return DateTime(day.year, day.month, day.day, time.hour, time.minute);
  }

  String? get _pickupError =>
      ListingValidators.pickup(_at(_start), _at(_end), widget.now());

  void _chooseDay(PickupDay day) => setState(() {
    _day = day;
    _timeError = PickupTimes.startError(_at(_start), widget.now());
  });

  Future<void> _chooseTime({required bool isStart}) async {
    final picked = await widget.timePicker(context, isStart ? _start : _end);
    if (picked == null || !mounted) return;

    final now = widget.now();
    final chosen = _at(picked);
    setState(() {
      if (isStart) {
        _timeError = PickupTimes.startError(chosen, now);
        if (_timeError != null) return;
        _start = picked;
        if (!_at(_end).isAfter(chosen)) {
          _end = TimeOfDay.fromDateTime(PickupTimes.defaultEnd(chosen));
        }
        _timeError = _pickupError;
      } else {
        _timeError = PickupTimes.endError(chosen, _at(_start), now);
        if (_timeError == null) _end = picked;
      }
    });
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    final complete =
        _formKey.currentState!.validate() &&
        _pickupError == null &&
        _repeat.isValid;
    setState(() {
      _submitted = true;
      _error = complete ? null : 'Check the highlighted fields.';
    });
    if (!complete) return;

    setState(() => _isSaving = true);
    final repository = context.read<ListingRepository>();
    try {
      final relisted = await repository.relist(
        id: widget.listing.id,
        quantityAvailable: int.parse(_stock.text.trim()),
        pickupStart: _at(_start),
        pickupEnd: _at(_end),
        paused: !_shown,
      );
      var listing = relisted.listing;
      String? repeatError;
      if (_repeat.changedFrom(widget.listing.repeat)) {
        try {
          listing = await repository.setRepeat(
            widget.listing.id,
            _repeat.value,
          );
        } on ApiException catch (e) {
          repeatError = e.message;
        }
      }
      if (!mounted) return;
      final navigator = Navigator.of(context);
      context.pop(listing);
      if (repeatError == null) return;
      // A frame later, so it replaces the page below's "back on sale" message.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!navigator.mounted) return;
        showFailureSnackBar(
          navigator.context,
          what:
              "${listing.title} is relisted, but its repeat settings weren't "
              'saved.',
          reason: repeatError!,
        );
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      final retryable =
          e.statusCode == null || e.statusCode! >= 500 || e.statusCode == 429;
      if (retryable) {
        showFailureSnackBar(
          context,
          what: "Couldn't relist ${widget.listing.title}.",
          reason: e.message,
          onRetry: _submit,
        );
      } else {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _usualHint(ThemeData theme) {
    final usual = _usual;
    if (usual == null) return const SizedBox.shrink(key: ValueKey('no-usual'));
    final note = IconNote(
      icon: Icons.insights_outlined,
      text: 'Usually sells about $usual (last 30 days)',
    );
    final large = LargeText.isLarge(context);
    final use = TextButton(
      key: const ValueKey('use-usual-stock'),
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: large
            ? const EdgeInsets.symmetric(horizontal: AppSpacing.xs)
            : null,
      ),
      onPressed: () => setState(() => _stock.text = '$usual'),
      child: Text('Use $usual', textAlign: TextAlign.center),
    );
    // At large text the button goes under the hint, lined up with it.
    return Padding(
      key: const ValueKey('usual-stock'),
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [note, use],
            )
          : Row(
              children: [
                Expanded(child: note),
                use,
              ],
            ),
    );
  }

  Widget _timeField(String label, TimeOfDay time, {required bool isStart}) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      onTap: () => _chooseTime(isStart: isStart),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIconConstraints: BoxConstraints(
            minWidth: IconTextField.iconBox(context),
            minHeight: 48,
          ),
          prefixIcon: Icon(Icons.schedule, size: LargeText.icon(context, 24)),
        ),
        child: Text(time.format(context)),
      ),
    );
  }

  Widget _summary(BuildContext context) => LayoutBuilder(
    builder: (context, box) =>
        _summaryCard(context, wide: _widePhoto(context, box.maxWidth)),
  );

  // On a narrow phone, at large text, or when the name would take more than
  // two lines beside the photo, the photo goes on top at the full width.
  bool _widePhoto(BuildContext context, double width) {
    if (LargeText.isCompact(context)) return true;
    final name = TextPainter(
      text: TextSpan(text: widget.listing.title, style: _nameStyle(context)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 2,
    )..layout(maxWidth: width - AppSpacing.md * 3 - _photoSize);
    final long = name.didExceedMaxLines;
    name.dispose();
    return long;
  }

  static const double _photoSize = 96;

  TextStyle? _nameStyle(BuildContext context) =>
      Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.w800);

  Widget _summaryCard(BuildContext context, {required bool wide}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final listing = widget.listing;
    // Darker than the usual grey, which is too faint on the green card.
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The full name is in Edit Listing; here it stays a few lines so the
        // form starts on the first screen.
        Text(
          listing.title,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: _nameStyle(context),
        ),
        const SizedBox(height: AppSpacing.xs),
        // Wraps to a second line rather than overflow.
        Wrap(
          spacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            Text(
              moneyLabel(listing.discountedPrice),
              style: theme.textTheme.titleMedium?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              moneyLabel(listing.originalPrice),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
                decoration: TextDecoration.lineThrough,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          '${listing.category ?? 'Other'} · '
          '${listing.isHalal == true ? 'Halal' : 'Non-Halal'}',
          style: muted,
        ),
        Text('Allergens: ${listing.allergenSummary}', style: muted),
      ],
    );
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.primaryPale,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: wide
          // The photo on top, kept short.
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClipRRect(
                  key: const ValueKey('relist-photo'),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: SizedBox(
                    height: 140,
                    child: ListingImage(
                      url: listing.cardImageUrl,
                      category: listing.category,
                      iconSize: 40,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                details,
              ],
            )
          // A square photo at the top left, however long the text beside it.
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  key: const ValueKey('relist-photo'),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: SizedBox.square(
                    dimension: _photoSize,
                    child: ListingImage(
                      url: listing.cardImageUrl,
                      category: listing.category,
                      iconSize: 40,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: details),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope<Object?>(
      canPop: !_dirty || _isSaving,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _back();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Relist Item')),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ScrollEdgeFade(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _summary(context),
                    const SizedBox(height: AppSpacing.lg),
                    IconTextField(
                      label: 'Stock',
                      icon: Icons.inventory_2_outlined,
                      controller: _stock,
                      keyboardType: TextInputType.number,
                      validator: ListingValidators.stock,
                    ),
                    SizeFadeSwitcher(child: _usualHint(theme)),
                    Padding(
                      padding: const EdgeInsets.only(
                        top: AppSpacing.lg,
                        bottom: AppSpacing.sm,
                      ),
                      child: Text(
                        'Pickup Time',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    PickupDayChoice(day: _day, onChanged: _chooseDay),
                    const SizedBox(height: AppSpacing.md),
                    // Side by side while a time fits on one line in each.
                    if (!IconTextField.pairFits(
                      context,
                      MediaQuery.sizeOf(context).width - AppSpacing.md * 2,
                      '12:30 PM',
                    )) ...[
                      _timeField('Start', _start, isStart: true),
                      const SizedBox(height: AppSpacing.md),
                      _timeField('End', _end, isStart: false),
                    ] else
                      Row(
                        children: [
                          Expanded(
                            child: _timeField('Start', _start, isStart: true),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: _timeField('End', _end, isStart: false),
                          ),
                        ],
                      ),
                    if (_timeError != null ||
                        (_submitted && _pickupError != null))
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.sm),
                        child: Text(
                          _timeError ?? _pickupError!,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ),
                    const SizedBox(height: AppSpacing.sm),
                    RepeatSettings(
                      draft: _repeat,
                      fallbackStock: () => _stock.text,
                      enabled: !_isSaving,
                      showErrors: _submitted,
                      onChanged: () => setState(() {}),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(
                        top: AppSpacing.lg,
                        bottom: AppSpacing.xs,
                      ),
                      child: Text(
                        'Availability',
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    SwitchRow(
                      switchKey: const ValueKey('relist-shown-switch'),
                      title: const Text('Show to Customers'),
                      subtitle: SizeFadeSwitcher(
                        inTurn: true,
                        child: Text(
                          _shown
                              ? 'Customers can find and order this once relisted.'
                              : 'Customers won\'t see this yet. Turn it on from the '
                                    'listing when you\'re ready.',
                          key: ValueKey(_shown),
                        ),
                      ),
                      value: _shown,
                      onChanged: _isSaving
                          ? null
                          : (value) => setState(() => _shown = value),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    ErrorText(_error),
                    AppButton(
                      label: 'Relist Item',
                      isLoading: _isSaving,
                      onPressed: _submit,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    const IconNote(
                      icon: Icons.info_outline,
                      text: 'Other details can be edited while the listing is live.',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
