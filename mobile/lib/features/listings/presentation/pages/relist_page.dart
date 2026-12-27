import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/widgets/error_text.dart';
import '../../data/listing_repository.dart';
import '../../domain/listing.dart';
import '../../domain/listing_validators.dart';
import '../../domain/pickup_times.dart';
import '../../../orders/presentation/widgets/fold_switcher.dart';
import '../../../sales/domain/sales_summary.dart';
import '../widgets/food_thumbnail.dart';
import '../widgets/listing_image.dart';
import '../widgets/pickup_day_choice.dart';
import '../widgets/repeat_settings.dart';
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
      final listing = _repeat.changedFrom(widget.listing.repeat)
          ? await repository.setRepeat(widget.listing.id, _repeat.value)
          : relisted.listing;
      if (mounted) context.pop(listing);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _usualHint(ThemeData theme) {
    final usual = _usual;
    if (usual == null) return const SizedBox.shrink(key: ValueKey('no-usual'));
    return Padding(
      key: const ValueKey('usual-stock'),
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Row(
        children: [
          Icon(Icons.insights_outlined, size: 16, color: AppColors.textMuted),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              'Usually sells about $usual (last 30 days)',
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textMuted,
              ),
            ),
          ),
          TextButton(
            key: const ValueKey('use-usual-stock'),
            onPressed: () => setState(() => _stock.text = '$usual'),
            child: Text('Use $usual'),
          ),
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
          prefixIcon: const Icon(Icons.schedule),
        ),
        child: Text(time.format(context)),
      ),
    );
  }

  Widget _summary(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final listing = widget.listing;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.primaryPale,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      // The photo runs the full height of the text beside it.
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              key: const ValueKey('relist-photo'),
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: PhotoColumn(
                width: 96,
                child: ListingImage(
                  url: listing.cardImageUrl,
                  category: listing.category,
                  iconSize: 40,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    listing.title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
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
                          color: AppColors.textMuted,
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
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Relist Item')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _summary(context),
                const SizedBox(height: AppSpacing.lg),
                AppTextField(
                  label: 'Stock',
                  icon: Icons.inventory_2_outlined,
                  controller: _stock,
                  keyboardType: TextInputType.number,
                  validator: ListingValidators.stock,
                ),
                FoldSwitcher(child: _usualHint(theme)),
                Padding(
                  padding: const EdgeInsets.only(
                    top: AppSpacing.lg,
                    bottom: AppSpacing.sm,
                  ),
                  child: Text(
                    'Pickup time',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                PickupDayChoice(day: _day, onChanged: _chooseDay),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    Expanded(child: _timeField('Start', _start, isStart: true)),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: _timeField('End', _end, isStart: false)),
                  ],
                ),
                if (_timeError != null || (_submitted && _pickupError != null))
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
                SwitchListTile(
                  key: const ValueKey('relist-shown-switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Show to Customers'),
                  subtitle: FoldSwitcher(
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
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.info_outline,
                      size: 16,
                      color: AppColors.textMuted,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        'Other details can be edited while the listing is live.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
