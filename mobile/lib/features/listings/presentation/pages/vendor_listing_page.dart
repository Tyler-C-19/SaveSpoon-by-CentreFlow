import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/auto_refresh.dart';
import '../providers/listing_changes.dart';
import '../../data/listing_repository.dart';
import '../../domain/listing.dart';
import '../../../sales/domain/sales_summary.dart';
import '../widgets/category_picker.dart';
import '../widgets/active_orders_note.dart';
import '../widgets/delete_listing_flow.dart';
import '../widgets/listing_card.dart';
import '../widgets/listing_image.dart';
import '../widgets/repeat_sheet.dart';
import '../../../orders/presentation/widgets/fold_switcher.dart';
import '../widgets/stock_changed_dialog.dart';
import '../widgets/stock_editor.dart';

DateTime _systemNow() => DateTime.now();

Future<Listing?> _editNothing(BuildContext context, Listing listing) async =>
    null;

class VendorListingPage extends StatefulWidget {
  const VendorListingPage({
    super.key,
    required this.listingId,
    required this.onRelist,
    this.onEdit = _editNothing,
    this.onViewOrders,
    this.initial,
    this.now = _systemNow,
  });

  final String listingId;
  final Listing? initial;
  // Opens the Relist Item step; returns the listing once it is back on sale.
  final Future<Listing?> Function(BuildContext context, Listing listing)
  onRelist;
  // Opens Edit Listing; returns the listing once changes are saved.
  final Future<Listing?> Function(BuildContext context, Listing listing) onEdit;
  // Opens the vendor's Orders tab from the locked Delete Listing note.
  final void Function(BuildContext context)? onViewOrders;
  final DateTime Function() now;

  @override
  State<VendorListingPage> createState() => _VendorListingPageState();
}

class _VendorListingPageState extends State<VendorListingPage>
    with AutoRefresh, ReloadOnListingChanges {
  late Listing? _listing = widget.initial;
  late int _draft = widget.initial?.quantityAvailable ?? 0;
  int? _pastSold;
  // Earlier rounds of this item; null until loaded (or if they couldn't
  // load, which leaves the section out).
  PreviouslySold? _previous;
  int _activeOrders = 0;
  String? _error;
  bool _savingStock = false;
  bool _switching = false;
  bool _deleting = false;

  ListingRepository get _repository => context.read<ListingRepository>();

  bool get _dirty {
    final listing = _listing;
    return listing != null && _draft != listing.quantityAvailable;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Future<void> autoRefresh() => _load();

  Future<void> _load() async {
    _loadPreviouslySold();
    try {
      final own = await _repository.fetchMineOne(widget.listingId);
      if (!mounted) return;
      _pastSold = own.pastSold;
      _activeOrders = own.activeOrderCount;
      _show(own.listing);
    } on ApiException catch (e) {
      if (mounted && _listing == null) setState(() => _error = e.message);
    }
  }

  Future<void> _loadPreviouslySold() async {
    try {
      final previous = await _repository.fetchPreviouslySold(widget.listingId);
      if (mounted) setState(() => _previous = previous);
    } on ApiException {
      // The rest of the page still works; the next refresh tries again.
    }
  }

  static bool _isWhole(double average) => average == average.roundToDouble();

  // An average that isn't whole reads as the whole numbers around it: 5.5 is
  // "5 to 6".
  static String _range(double average) =>
      '${average.floor()} to ${average.floor() + 1}';

  // "Previously Sold": the item's other times on sale (same name) in the last
  // 30 days, in plain sentences rather than figure labels, as a guide to how
  // much to put up.
  Widget _previouslySold(Listing listing, PreviouslySold previous) {
    final theme = Theme.of(context);
    if (previous.rounds == 0) {
      return _section('Previously Sold', [
        Text(
          'Not sold before in the last 30 days.',
          key: const ValueKey('previously-sold-none'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: AppColors.textMuted,
          ),
        ),
      ]);
    }
    final times = previous.rounds == 1
        ? 'the 1 other time'
        : 'the ${previous.rounds} other times';
    final sold = previous.averageSold;
    final headline = sold <= 0
        ? 'None sold $times it was listed'
        : sold < 1
        ? "Less than 1 sold each time it's listed"
        : _isWhole(sold)
        ? "About ${sold.round()} sold each time it's listed"
        : "${_range(sold)} sold each time it's listed";
    final share = previous.soldShare;
    final offered = previous.averageOffered;
    final putUp = _isWhole(offered)
        ? 'about ${offered.round()} ${offered.round() == 1 ? 'item' : 'items'}'
        : '${_range(offered)} items';
    return _section(
      'Previously Sold',
      [
        Text(
          headline,
          key: const ValueKey('previously-sold-headline'),
          style: theme.textTheme.titleMedium?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          share == null
              ? 'You usually put up $putUp.'
              : 'You usually put up $putUp, and '
                    '${share == 0 && sold > 0 ? 'less than 1' : share}% of them '
                    'sold.',
          key: const ValueKey('previously-sold-detail'),
          style: theme.textTheme.bodyMedium,
        ),
      ],
      // Where the figures come from, in a bubble at the right of the
      // heading.
      trailing: Tooltip(
        key: const ValueKey('previously-sold-info'),
        triggerMode: TooltipTriggerMode.tap,
        showDuration: const Duration(seconds: 6),
        margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        // Short, and without the item's name, which is already the page
        // title and can be 80 characters long.
        message:
            'Based on the last '
            '${previous.rounds == 1 ? 'time' : '${previous.rounds} times'} '
            'you listed this item (or one with the same name) in the past 30 '
            'days.',
        child: const SizedBox.square(
          dimension: 40,
          child: Icon(
            Icons.info_outline,
            size: 20,
            semanticLabel: 'About these figures',
            color: AppColors.textMuted,
          ),
        ),
      ),
    );
  }

  // Shows the latest listing, keeping a stock change the vendor hasn't saved.
  void _show(Listing listing) {
    setState(() {
      if (!_dirty) _draft = listing.quantityAvailable;
      _listing = listing;
      _error = null;
    });
  }

  void _message(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _saveStock({int? expected}) async {
    final listing = _listing!;
    setState(() => _savingStock = true);
    try {
      final saved = await _repository.updateStock(
        id: listing.id,
        quantity: _draft,
        expectedQuantity: expected ?? listing.quantityAvailable,
      );
      if (!mounted) return;
      setState(() {
        _listing = saved;
        _draft = saved.quantityAvailable;
      });
      _message('Stock updated to ${saved.quantityAvailable}.');
    } on StockChangedException catch (e) {
      if (!mounted) return;
      setState(() {
        _listing = e.current;
        _savingStock = false;
      });
      await _confirmStock(e);
    } on ApiException catch (e) {
      if (!mounted) return;
      _message(e.message);
      await _load();
    } finally {
      if (mounted) setState(() => _savingStock = false);
    }
  }

  Future<void> _confirmStock(StockChangedException e) async {
    final current = e.current.quantityAvailable;
    final setAnyway = await askAboutStockChange(
      context,
      message: e.message,
      current: current,
      wanted: _draft,
    );
    if (!mounted) return;
    if (setAnyway == true) {
      await _saveStock(expected: current);
    } else {
      setState(() => _draft = current);
    }
  }

  Future<void> _setShown(bool shown) async {
    setState(() => _switching = true);
    try {
      final saved = await _repository.setPaused(_listing!.id, paused: !shown);
      if (!mounted) return;
      _show(saved);
      _message(
        shown ? 'Customers can see this listing again.' : 'Listing turned off.',
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      _message(e.message);
      await _load();
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  Future<void> _relist() async {
    final relisted = await widget.onRelist(context, _listing!);
    if (relisted == null || !mounted) return;
    _message('${relisted.title} is back on sale.');
    await _load();
  }

  Future<void> _changeRepeat() async {
    final saved = await showRepeatSheet(
      context,
      listing: _listing!,
      repository: _repository,
    );
    if (saved == null || !mounted) return;
    _message(
      saved.repeat == null
          ? '${saved.title} no longer repeats.'
          : '${saved.title} repeats: ${saved.repeat!.daysLabel}.',
    );
    await _load();
  }

  Future<void> _edit() async {
    final saved = await widget.onEdit(context, _listing!);
    if (saved == null || !mounted) return;
    // Queued after any photo message from the form, rather than replacing it.
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Changes saved.')));
    await _load();
  }

  Future<void> _delete() async {
    final listing = _listing!;
    setState(() => _deleting = true);
    final deleted = await runDeleteListingFlow(
      context,
      repository: _repository,
      listing: listing,
      activeOrders: _activeOrders,
    );
    if (!mounted) return;
    setState(() => _deleting = false);
    if (!deleted) {
      await _load();
      return;
    }
    // The message stays up on the Listings tab after this page closes.
    _message('${listing.title} deleted.');
    Navigator.of(context).pop();
  }

  Widget _figure(
    String label,
    int value, {
    required String key,
    bool alignStart = false,
  }) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: alignStart
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppColors.textMuted,
          ),
        ),
        Text(
          '$value',
          key: ValueKey(key),
          style: theme.textTheme.titleLarge?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final listing = _listing;
    return Scaffold(
      appBar: AppBar(title: Text(listing?.title ?? 'Listing')),
      body: listing != null
          ? RefreshIndicator(onRefresh: _load, child: _details(listing))
          : _error == null
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: AppSpacing.sm),
                    TextButton(
                      onPressed: () {
                        setState(() => _error = null);
                        _load();
                      },
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _section(String title, List<Widget> children, {Widget? trailing}) {
    final theme = Theme.of(context);
    final heading = Text(
      title,
      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
    );
    return Container(
      margin: const EdgeInsets.only(top: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (trailing == null)
            heading
          else
            Row(
              children: [
                Expanded(child: heading),
                trailing,
              ],
            ),
          const SizedBox(height: AppSpacing.sm),
          ...children,
        ],
      ),
    );
  }

  Widget _note(String text, {IconData icon = Icons.info_outline}) {
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: AppColors.textMuted);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: AppColors.textMuted),
          const SizedBox(width: AppSpacing.xs),
          Expanded(child: Text(text, style: style)),
        ],
      ),
    );
  }

  Widget _details(Listing listing) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final now = widget.now();
    final canChange = listing.canChangeAt(now);
    final ended = listing.canRelistAt(now);
    final unlisted = listing.unlistedLabelAt(now);
    final endTime = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(listing.pickupEnd));
    final description = listing.description;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        ClipRRect(
          key: const ValueKey('listing-image'),
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: SizedBox(
            height: 200,
            child: ListingImage(
              url: listing.imageUrl,
              placeholderUrl: listing.imageThumbUrl,
              category: listing.category,
              greyed: unlisted != null,
              greyColor: AppColors.unlisted,
              iconSize: 80,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: [
            Expanded(
              child: Text(
                listing.title,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: unlisted == null
                    ? AppColors.primaryPale
                    : AppColors.warningPale,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Text(
                unlisted ?? 'Listed',
                key: const ValueKey('listing-status'),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: unlisted == null
                      ? colors.primary
                      : AppColors.onWarning,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              moneyLabel(listing.discountedPrice),
              style: theme.textTheme.titleLarge?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(
              moneyLabel(listing.originalPrice),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: AppColors.textMuted,
                decoration: TextDecoration.lineThrough,
              ),
            ),
          ],
        ),
        if (listing.vendorSuspended && !listing.isRemoved)
          _section(Listing.hiddenLabel, [
            KeyedSubtree(
              key: const ValueKey('hidden-note'),
              child: _note(Listing.hiddenMessage, icon: Icons.gavel),
            ),
          ]),
        if (listing.isRemoved)
          _section(Listing.removedLabel, [
            KeyedSubtree(
              key: const ValueKey('removed-note'),
              child: _note(
                '${listing.removedMessage} Customers can no longer see or '
                'order it.\n\nOrders already placed still need to be '
                'prepared and collected.\n\nIf you think this is a mistake, '
                'email support@savespoon.com to appeal.',
                icon: Icons.block_outlined,
              ),
            ),
          ])
        else ...[
          _section('Stock', [
            Row(
              children: [
                if (ended)
                  _figure(
                    'Stock Left',
                    listing.quantityAvailable,
                    key: 'stock-left',
                    alignStart: true,
                  )
                else
                  StockEditor(
                    value: _draft,
                    onChanged: canChange && !_savingStock
                        ? (value) => setState(() => _draft = value)
                        : null,
                  ),
                const Spacer(),
                _figure('Sold Today', listing.soldCount, key: 'sold-today'),
                const SizedBox(width: AppSpacing.md),
                _figure(
                  'Total Sold',
                  (_pastSold ?? 0) + listing.soldCount,
                  key: 'total-sold',
                ),
              ],
            ),
            if (ended && listing.repeat != null)
              _note(
                'Pickup has ended. It goes back on sale by itself on the next '
                'repeat day, or relist it now.',
                icon: Icons.event_repeat,
              )
            else if (ended)
              _note(
                'Pickup window has ended for today. Relist to put it back on sale.',
                icon: Icons.event_busy_outlined,
              )
            else if (listing.quantityAvailable <= 0)
              _note(
                'Adding stock puts this item back on sale until pickup ends at '
                '$endTime.',
              ),
            const SizedBox(height: AppSpacing.md),
            if (ended)
              FilledButton.icon(
                key: const ValueKey('relist-button'),
                onPressed: _relist,
                icon: const Icon(Icons.replay),
                label: const Text('Relist'),
              )
            else
              AppButton(
                label: 'Save Changes',
                isLoading: _savingStock,
                onPressed: canChange && _dirty ? _saveStock : null,
              ),
          ]),
          if (_previous case final previous?)
            _previouslySold(listing, previous),
          _section('Availability', [
            SwitchListTile(
              key: const ValueKey('shown-switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Show to Customers'),
              subtitle: FoldSwitcher(
                child: Text(
                  listing.isPaused
                      ? 'Turned off. Customers cannot see or order this.'
                      : 'Customers can find and order this while it has stock.',
                  key: ValueKey(listing.isPaused),
                ),
              ),
              value: !listing.isPaused,
              onChanged: canChange && !_switching ? _setShown : null,
            ),
            if (ended)
              _note(
                'Pickup window has ended for today.',
                icon: Icons.event_busy_outlined,
              )
            else if (listing.isPaused)
              _note(
                'Orders already placed still need to be prepared and collected.',
              ),
          ]),
          _section(
            'Repeat',
            [
              InkWell(
                key: const ValueKey('repeat-row'),
                borderRadius: BorderRadius.circular(AppRadius.md),
                onTap: _deleting ? null : _changeRepeat,
                child: FoldSwitcher(
                  child: Column(
                    key: ValueKey(listing.repeat?.label),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _InfoRow(
                        icon: Icons.event_repeat,
                        label: 'Repeat on set days',
                        value: listing.repeat?.label ?? 'Off',
                      ),
                      _note(
                        listing.repeat == null
                            ? 'Relist it yourself after each pickup ends.'
                            : 'Goes back on sale by itself after each pickup '
                                  'ends, at the same times.',
                      ),
                    ],
                  ),
                ),
              ),
            ],
            trailing: TextButton(
              key: const ValueKey('change-repeat'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              ),
              onPressed: _deleting ? null : _changeRepeat,
              child: Text(listing.repeat == null ? 'Set Up' : 'Change'),
            ),
          ),
        ],
        _section('Details', [
          _InfoRow(
            icon: Icons.schedule,
            label: 'Pickup time',
            value: pickupLabel(context, listing),
          ),
          _InfoRow(
            icon: categoryIcon(listing.category),
            label: 'Category',
            value: listing.category ?? 'Other',
          ),
          _InfoRow(
            icon: Icons.verified_outlined,
            label: 'Halal',
            value: listing.isHalal == true ? 'Yes' : 'No',
          ),
          _InfoRow(
            icon: Icons.info_outline,
            label: 'Allergens',
            value: listing.allergenSummary,
          ),
          if (description != null && description.isNotEmpty)
            _InfoRow(
              icon: Icons.notes_outlined,
              label: 'Description',
              value: description,
            ),
        ]),
        const SizedBox(height: AppSpacing.lg),
        // Ended listings are relisted first, then edited.
        if (canChange) ...[
          FilledButton.icon(
            key: const ValueKey('edit-listing'),
            onPressed: _deleting ? null : _edit,
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Edit Listing'),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        FilledButton.icon(
          key: const ValueKey('delete-listing'),
          style: FilledButton.styleFrom(
            backgroundColor: colors.error,
            foregroundColor: colors.onError,
          ),
          onPressed: _deleting || _activeOrders > 0 ? null : _delete,
          icon: Icon(
            _activeOrders > 0 ? Icons.lock_outline : Icons.delete_outline,
          ),
          label: const Text('Delete Listing'),
        ),
        if (_activeOrders > 0)
          ActiveOrdersNote(
            key: const ValueKey('delete-locked'),
            count: _activeOrders,
            onViewOrders: widget.onViewOrders == null
                ? null
                : () => widget.onViewOrders!(context),
          ),
        const SizedBox(height: AppSpacing.lg),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: theme.colorScheme.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
                Text(
                  value,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
