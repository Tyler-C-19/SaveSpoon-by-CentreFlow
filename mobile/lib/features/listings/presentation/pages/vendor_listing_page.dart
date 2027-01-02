import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/auto_refresh.dart';
import '../../../../core/widgets/failure_snack_bar.dart';
import '../../../../core/widgets/first_line_icon.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/switch_row.dart';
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
import '../widgets/size_fade.dart';
import '../widgets/stock_changed_dialog.dart';
import '../widgets/stock_editor.dart';
import '../../../vendor_orders/presentation/widgets/vendor_layout.dart';
import 'relist_page.dart';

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

  static const String title = 'Listing Details';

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
  int _unpaidOrders = 0;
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
      _unpaidOrders = own.unpaidOrderCount;
      _show(own.listing);
    } on ApiException catch (e) {
      if (mounted && _listing == null) setState(() => _error = e.message);
    } catch (_) {
      if (mounted && _listing == null) {
        setState(() => _error = ServerMessages.unreadable);
      }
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
        child: SizedBox.square(
          dimension: 48,
          child: Icon(
            Icons.info_outline,
            size: LargeText.icon(context, 20),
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
      showFailureSnackBar(
        context,
        what: "Couldn't update the stock.",
        reason: e.message,
      );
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
      showFailureSnackBar(
        context,
        what: shown
            ? "Couldn't show this listing."
            : "Couldn't turn this listing off.",
        reason: e.message,
      );
      await _load();
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  Future<void> _relist() async {
    final relisted = await widget.onRelist(context, _listing!);
    if (relisted == null || !mounted) return;
    _message(relistedMessage(relisted));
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

  // The stock and the sold figures on one row while they fit; otherwise the
  // stock fills its own row and the sold figures share the next one.
  Widget _stockRow(
    Listing listing, {
    required bool ended,
    required ValueChanged<int>? onChanged,
  }) {
    final left = listing.quantityAvailable;
    final sold = listing.soldCount;
    final total = (_pastSold ?? 0) + sold;
    return LayoutBuilder(
      key: const ValueKey('stock-row'),
      builder: (context, box) {
        final stock = ended
            ? _figureWidth('Stock Left', left)
            : StockEditor.widthOf(context);
        final fits =
            stock +
                AppSpacing.xs +
                _figureWidth('Sold Today', sold) +
                AppSpacing.md +
                _figureWidth('Total Sold', total) <=
            box.maxWidth;
        final align = fits ? CrossAxisAlignment.end : CrossAxisAlignment.center;
        final soldToday = _figure(
          'Sold Today',
          sold,
          key: 'sold-today',
          align: align,
        );
        final totalSold = _figure(
          'Total Sold',
          total,
          key: 'total-sold',
          align: align,
        );
        final stockPart = ended
            ? _figure(
                'Stock Left',
                left,
                key: 'stock-left',
                align: fits
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.center,
              )
            : StockEditor(value: _draft, onChanged: onChanged, expand: !fits);
        if (fits) {
          return Row(
            children: [
              stockPart,
              const Spacer(),
              soldToday,
              const SizedBox(width: AppSpacing.md),
              totalSold,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            stockPart,
            const SizedBox(height: AppSpacing.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: soldToday),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: totalSold),
              ],
            ),
          ],
        );
      },
    );
  }

  TextStyle? get _figureLabelStyle =>
      Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: AppColors.textMuted);

  TextStyle? get _figureValueStyle {
    final theme = Theme.of(context);
    return theme.textTheme.titleLarge?.copyWith(
      color: theme.colorScheme.primary,
      fontWeight: FontWeight.w800,
    );
  }

  double _figureWidth(String label, int value) => math
      .max(
        textWidthOf(context, label, _figureLabelStyle),
        textWidthOf(context, '$value', _figureValueStyle),
      )
      .ceilToDouble();

  Widget _figure(
    String label,
    int value, {
    required String key,
    required CrossAxisAlignment align,
  }) {
    return Column(
      crossAxisAlignment: align,
      children: [
        Text(label, textAlign: TextAlign.center, style: _figureLabelStyle),
        Text('$value', key: ValueKey(key), style: _figureValueStyle),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final listing = _listing;
    return Scaffold(
      appBar: AppBar(title: const Text(VendorListingPage.title)),
      body: listing != null
          ? RefreshIndicator(onRefresh: _load, child: _details(listing))
          : _error == null
          ? const Center(child: CircularProgressIndicator())
          : LayoutBuilder(
              builder: (context, constraints) => ScrollEdgeFade(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.lg,
                    AppSpacing.lg,
                    AppSpacing.lg + MediaQuery.paddingOf(context).bottom,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight - AppSpacing.lg * 2,
                    ),
                    child: Center(
                      child: LoadError(
                        title: "Couldn't load this listing",
                        message: _error!,
                        onRetry: () {
                          setState(() => _error = null);
                          _load();
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _section(
    String title,
    List<Widget> children, {
    Widget? trailing,
    double trailingHeight = 48,
  }) {
    final theme = Theme.of(context);
    final heading = Text(
      title,
      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
    );
    // The heading sits where it would without the button beside it.
    final line = MediaQuery.textScalerOf(
      context,
    ).scale((heading.style?.fontSize ?? 16) * (heading.style?.height ?? 1.5));
    final spare = trailing == null
        ? 0.0
        : math.max(0.0, trailingHeight - line) / 2;
    return Container(
      margin: const EdgeInsets.only(top: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.md)
          .copyWith(top: math.max(0.0, AppSpacing.md - spare)),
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
          SizedBox(height: math.max(0.0, AppSpacing.sm - spare)),
          ...children,
        ],
      ),
    );
  }

  Widget _note(String text, {IconData icon = Icons.info_outline}) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.sm),
    child: IconNote(icon: icon, text: text),
  );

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

    // The full name is in Edit Listing; the heading stays a few lines so
    // the stock card starts on the first screen.
    final name = Text(
      listing.title,
      key: const ValueKey('listing-name'),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w800,
      ),
    );
    // Never more than 40% of the screen, whatever the text size.
    final photoHeight = (MediaQuery.sizeOf(context).height * 0.4).clamp(
      120.0,
      200.0,
    );

    return ScrollEdgeFade(
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.md + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          ClipRRect(
            key: const ValueKey('listing-image'),
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: SizedBox(
              height: photoHeight,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ListingImage(
                    url: listing.imageUrl,
                    placeholderUrl: listing.imageThumbUrl,
                    category: listing.category,
                    greyed: unlisted != null,
                    greyColor: AppColors.unlisted,
                    iconSize: 80,
                  ),
                  Positioned(
                    top: AppSpacing.md,
                    left: 0,
                    child: _StatusRibbon(
                      text: unlisted ?? 'Listed',
                      color: unlisted == null
                          ? colors.primary
                          : AppColors.endingSoon,
                      fill: unlisted == null
                          ? AppColors.page
                          : AppColors.endingSoonPale,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          name,
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            key: const ValueKey('listing-prices'),
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Text(
                moneyLabel(listing.discountedPrice),
                style: theme.textTheme.titleLarge?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: AppSpacing.sm, height: AppSpacing.xs),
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
              _stockRow(
                listing,
                ended: ended,
                onChanged: canChange && !_savingStock
                    ? (value) => setState(() => _draft = value)
                    : null,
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
                  icon: LargeText.buttonLead(context, const Icon(Icons.replay)),
                  label: const Text('Relist', textAlign: TextAlign.center),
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
              SwitchRow(
                switchKey: const ValueKey('shown-switch'),
                title: const Text('Show to Customers'),
                subtitle: SizeFadeSwitcher(
                  inTurn: true,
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
                  child: SizeFadeSwitcher(
                    inTurn: true,
                    child: Column(
                      key: ValueKey(listing.repeat?.label),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _InfoRow(
                          icon: Icons.event_repeat,
                          label: 'Repeat on Set Days',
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
              trailingHeight: 40,
              trailing: TextButton(
                key: const ValueKey('change-repeat'),
                // The row under it opens the same choices.
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 40),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.only(left: AppSpacing.md),
                ),
                onPressed: _deleting ? null : _changeRepeat,
                child: Text(
                  listing.repeat == null ? 'Set Up' : 'Change',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ],
          _section('Details', [
            _InfoRow(
              icon: Icons.schedule,
              label: 'Pickup time',
              value: keepTogether(pickupLabel(context, listing)),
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
              icon: LargeText.buttonLead(
                context,
                const Icon(Icons.edit_outlined),
              ),
              label: const Text('Edit Listing', textAlign: TextAlign.center),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          OutlinedButton.icon(
            key: const ValueKey('delete-listing'),
            // Locked, it greys out whole, its outline too.
            style: AppButtonStyles.danger(context).copyWith(
              side: WidgetStateProperty.resolveWith(
                (states) => BorderSide(
                  color: states.contains(WidgetState.disabled)
                      ? colors.onSurface.withValues(alpha: 0.12)
                      : colors.error,
                ),
              ),
            ),
            onPressed: _deleting || _activeOrders > 0 ? null : _delete,
            icon: LargeText.buttonLead(
              context,
              Icon(
                _activeOrders > 0 ? Icons.lock_outline : Icons.delete_outline,
              ),
            ),
            label: const Text('Delete Listing', textAlign: TextAlign.center),
          ),
          if (_activeOrders > 0)
            ActiveOrdersNote(
              key: const ValueKey('delete-locked'),
              count: _activeOrders,
              unpaid: _unpaidOrders,
              onViewOrders: widget.onViewOrders == null
                  ? null
                  : () => widget.onViewOrders!(context),
            ),
          const SizedBox(height: AppSpacing.lg),
        ],
      ),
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
    final labelStyle = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TwoLineIcon(
            icon,
            color: theme.colorScheme.primary,
            titleStyle: labelStyle,
            lineStyle: theme.textTheme.bodyMedium,
          ),
          SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: labelStyle),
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

// "Listed" or why it isn't, on the photo's left edge like the ribbons on
// listing cards. It stops growing early so it stays a small corner.
class _StatusRibbon extends StatelessWidget {
  const _StatusRibbon({
    required this.text,
    required this.color,
    required this.fill,
  });

  final String text;
  final Color color;
  final Color fill;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      key: const ValueKey('listing-status-ribbon'),
      decoration: BoxDecoration(
        color: fill,
        border: Border.all(color: color),
        borderRadius: const BorderRadius.horizontal(
          right: Radius.circular(AppRadius.md),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        child: Text(
          text,
          key: const ValueKey('listing-status'),
          textScaler: LargeText.ribbonScaler(context),
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(color: color, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
