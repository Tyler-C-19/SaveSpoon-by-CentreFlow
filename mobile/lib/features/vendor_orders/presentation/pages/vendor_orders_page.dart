import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/chip_row.dart';
import '../../../../core/widgets/failure_snack_bar.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/sheet_heading.dart';
import '../../../notifications/presentation/providers/notifications_controller.dart';
import '../../../orders/presentation/widgets/order_card.dart';
import '../../data/vendor_order_repository.dart';
import '../../domain/order_group.dart';
import '../../domain/vendor_order.dart';
import '../widgets/today_summary.dart';
import 'scan_pickup_page.dart';
import '../widgets/vendor_cancel_dialog.dart';
import '../widgets/vendor_layout.dart';
import '../widgets/vendor_order_card.dart';

// The stall's Orders tab: today's summary, then every order by pickup day.
class VendorOrdersPage extends StatefulWidget {
  const VendorOrdersPage({
    super.key,
    this.listingId,
    this.listingName,
    this.onOpenOrder,
    this.onClearFilter,
    this.onPickItem,
  });

  // Shows only this listing's orders.
  final String? listingId;
  final String? listingName;
  final Future<void> Function(BuildContext context, String orderId)?
  onOpenOrder;
  final void Function(BuildContext context)? onClearFilter;
  // Shows one item's orders, chosen from the All Items list.
  final void Function(BuildContext context, String listingId, String name)?
  onPickItem;

  static const Map<VendorOrderTab, (String, String)> emptyText = {
    VendorOrderTab.all: (
      'No orders yet',
      'Orders customers place will show here.',
    ),
    VendorOrderTab.upcoming: (
      'No upcoming orders',
      'Orders waiting for pickup will show here.',
    ),
    VendorOrderTab.history: (
      'No past orders',
      'Collected, cancelled and ended orders will show here.',
    ),
  };

  static const Map<VendorOrderTab, String> subtitleText = {
    VendorOrderTab.all: 'Every order, newest first.',
    VendorOrderTab.upcoming: 'Orders still to collect, soonest pickup first.',
    VendorOrderTab.history:
        'Collected, cancelled and ended orders, newest first.',
  };

  @override
  State<VendorOrdersPage> createState() => _VendorOrdersPageState();
}

class _VendorOrdersPageState extends State<VendorOrdersPage> {
  static const double _loadMoreDistance = 400;
  static const double _fade = 32;
  // Cards an Older or Later bucket shows before the rest fold into a row.
  static const int _collapsedShown = 3;

  final ScrollController _scroll = ScrollController();
  late final AppLifecycleListener _lifecycle;

  VendorOrderTab _tab = VendorOrderTab.upcoming;
  List<OrderGroup>? _groups;
  TodaySummary? _summary;
  String? _error;
  String? _loadMoreError;
  bool _hasMore = false;
  bool _loadingMore = false;
  int _page = 1;
  int _requestId = 0;
  bool? _visible;
  int? _seenVersion;
  bool _confirmingAll = false;
  bool _cancellingAll = false;
  // Whether the summary's latest change animates: only changes the vendor
  // sees happen on this tab do. A change that arrives while the tab is
  // hidden (Flutter pauses its animations until the vendor comes back, so
  // they would play on arrival), on first load or on coming back shows
  // straight away.
  bool _animateSummary = false;
  // The same for the order cards: a card whose layout changes (a bundle
  // that a cancel turns into a single order) fades and glides to it only
  // when the vendor watches it happen.
  bool _animateCards = false;
  // The summary's first fade and grow in, after which the card's own size
  // animation is the only one, so two never chase each other.
  bool _summaryIntro = false;
  // Keeps the summary's state when the intro's size animation is dropped.
  final GlobalKey _summaryKey = GlobalKey();
  final Set<String> _busy = {};
  // Cards and day headers new in the latest watched reload, which open and
  // fade in rather than appear at once.
  Set<String> _arriving = {};
  final Set<String> _expandedGroups = {};

  VendorOrderRepository get _repository => VendorOrderRepository.of(context);

  // The latest summary, for the To Prepare sheet to follow while open.
  final ValueNotifier<TodaySummary?> _liveSummary = ValueNotifier(null);
  // How many of this page's own sheets are open. A sheet leaves the page in
  // view, so changes still animate under it; a page pushed on
  // top, such as an order's details, hides it.
  int _sheetsOpen = 0;

  bool get _showing =>
      mounted &&
      (_visible ?? true) &&
      (_sheetsOpen > 0 || (ModalRoute.of(context)?.isCurrent ?? true));

  Future<T> _inSheet<T>(Future<T> Function() open) async {
    _sheetsOpen++;
    try {
      return await open();
    } finally {
      _sheetsOpen--;
    }
  }

  void _showPrepare() =>
      _inSheet(() => showToPrepareSheet(context, _liveSummary));

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    VendorOrderRepository.changed.addListener(_changedElsewhere);
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_showing) _refresh();
      },
    );
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    final cameBack = _visible == false && visible;
    _visible = visible;
    if (cameBack) {
      _opening = false;
      // Changed on the page on top: the quiet reload already has the cards
      // right, so another reload now would only replace it.
      if (_changedWhileAway) {
        _changedWhileAway = false;
        return;
      }
      _refresh();
    }
  }

  // Redraws the cards when the next "New" tag is due to go.
  Timer? _newTagTimer;
  DateTime? _newTagAt;

  void _watchNewTags(List<OrderGroup> groups, DateTime now) {
    DateTime? next;
    for (final group in groups) {
      final until = newTagUntil(group, now);
      if (until != null && (next == null || until.isBefore(next))) next = until;
    }
    if (next == _newTagAt) return;
    _newTagTimer?.cancel();
    _newTagAt = next;
    if (next == null) return;
    _newTagTimer = Timer(next.difference(now), () {
      if (!mounted) return;
      setState(() {
        _newTagAt = null;
        _animateCards = _showing;
      });
    });
  }

  // Changed on a page on top, such as an order's details: reload now, out of
  // sight, so the cards are already right when the vendor comes back.
  bool _changedWhileAway = false;

  void _changedElsewhere() {
    if (!mounted || _showing) return;
    _changedWhileAway = true;
    _load(silent: true);
  }

  @override
  void dispose() {
    VendorOrderRepository.changed.removeListener(_changedElsewhere);
    _newTagTimer?.cancel();
    _liveSummary.dispose();
    _lifecycle.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < _loadMoreDistance &&
        _loadMoreError == null) {
      _loadMore();
    }
  }

  Future<void> _refresh({bool animate = false}) async {
    if (_page == 1 && !_loadingMore) {
      await _load(silent: true, animate: animate);
    }
  }

  Future<void> _loadSummary({required bool animate}) async {
    try {
      final summary = await _repository.fetchSummary(
        listingId: widget.listingId,
      );
      if (!mounted) return;
      final first = _summary == null;
      final showing = _showing;
      final intro = first && showing && summary.hasOrders;
      setState(() {
        _summary = summary;
        _liveSummary.value = summary;
        _animateSummary = animate && showing && !first;
        _summaryIntro = intro;
      });
      if (intro) {
        Future<void>.delayed(TodaySummaryCard.change, () {
          if (mounted) setState(() => _summaryIntro = false);
        });
      }
    } on ApiException {
      return;
    }
  }

  Future<void> _load({bool silent = false, bool animate = false}) async {
    final request = ++_requestId;
    final tab = _tab;
    unawaited(_loadSummary(animate: animate));
    try {
      final first = await _repository.fetchGroups(
        tab: tab,
        listingId: widget.listingId,
      );
      if (!mounted || request != _requestId) return;
      final before = _groups;
      setState(() {
        _animateCards = animate && _showing && before != null;
        _arriving = _animateCards
            ? _arrivals(before!, first.groups, DateTime.now())
            : {};
        _groups = first.groups;
        _hasMore = first.hasMore;
        _page = 1;
        _error = null;
        _loadMoreError = null;
        _loadingMore = false;
      });
    } on ApiException catch (e) {
      if (!mounted || request != _requestId) return;
      if (_groups == null) {
        setState(() => _error = e.message);
      } else if (!silent) {
        _say(e.message);
      }
    }
  }

  Future<void> _loadMore() async {
    if (!_hasMore || _loadingMore) return;
    final request = _requestId;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final next = await _repository.fetchGroups(
        tab: _tab,
        page: _page + 1,
        listingId: widget.listingId,
      );
      if (!mounted || request != _requestId) return;
      setState(() {
        _groups = [...?_groups, ...next.groups];
        _hasMore = next.hasMore;
        _page++;
        _loadingMore = false;
      });
    } on ApiException catch (e) {
      if (!mounted || request != _requestId) return;
      setState(() {
        _loadingMore = false;
        _loadMoreError = e.message;
      });
    }
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _showTab(VendorOrderTab tab) {
    if (tab == _tab) return;
    setState(() {
      _tab = tab;
      _groups = null;
      _error = null;
      _hasMore = false;
      _loadingMore = false;
      _expandedGroups.clear();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _load();
  }

  void _retry() {
    setState(() {
      _groups = null;
      _error = null;
    });
    _load();
  }

  // An order's details are open, and the tab hasn't reloaded since. Flutter
  // counts the tab as hidden until the page on top has finished sliding
  // away, so the reload waits until the tab is back in view
  // (didChangeDependencies).
  bool _opening = false;

  Future<void> _open(OrderGroup group) => _openOrder(group.first.id);

  Future<void> _openOrder(String orderId) async {
    final open = widget.onOpenOrder;
    if (open == null) return;
    _opening = true;
    await open(context, orderId);
    if (!mounted || !_opening) return;
    // Nothing covered the tab (it never went out of view), so reload now.
    if (_visible ?? true) {
      _opening = false;
      _refresh(animate: true);
    }
  }

  // Scan QR: full screen over the nav bar, then the scanned
  // order's details, like tapping its card.
  Future<void> _scan() async {
    final orderId = await Navigator.of(
      context,
      rootNavigator: true,
    ).push(MaterialPageRoute<String>(builder: (_) => const ScanPickupPage()));
    if (orderId != null && mounted) await _openOrder(orderId);
  }

  Future<void> _act(
    String key,
    Future<String?> Function() action, {
    required String what,
    bool cancel = false,
  }) async {
    setState(() => _busy.add(key));
    try {
      final message = await action();
      if (!mounted) return;
      if (message != null) _say(message);
    } on ApiException catch (e) {
      if (mounted) {
        _failed(
          what,
          e,
          () => _act(key, action, what: what, cancel: cancel),
          cancel: cancel,
        );
      }
    } finally {
      if (mounted) setState(() => _busy.remove(key));
    }
    if (mounted) await _load(silent: true, animate: true);
  }

  // A failed action's strip. At large text its first words are shorter, so
  // the reason isn't cut short.
  void _failed(
    String what,
    ApiException e,
    VoidCallback retry, {
    bool cancel = false,
  }) {
    showFailureSnackBar(
      context,
      what: LargeText.isLarge(context)
          ? (cancel ? 'Not cancelled.' : 'Not confirmed.')
          : what,
      reason: e.message,
      onRetry: retry,
    );
  }

  Future<void> _confirm(OrderGroup group) {
    final now = DateTime.now();
    final target = group.confirmableAt(now).first;
    return _act(group.key, what: "Couldn't confirm the order.", () async {
      final done = await _repository.confirm(
        target.id,
        wholeGroup: group.isGroup,
      );
      return done.length > 1
          ? '${done.length} orders confirmed.'
          : 'Order confirmed.';
    });
  }

  // One order, or Cancel All for a checkout's orders still open.
  Future<void> _cancel(OrderGroup group) async {
    final open = group.isGroup
        ? group.cancellableAt(DateTime.now())
        : [group.first];
    if (open.isEmpty) return;
    final ids = {for (final order in open) order.id};
    var others = 0;
    setState(() => _busy.add(group.key));
    try {
      final fresh = await _repository.fetchGroup(open.first.id);
      for (final item in fresh.orders) {
        if (ids.contains(item.id)) others += item.otherOpenForItem;
      }
    } on ApiException {
      others = 0;
    } finally {
      if (mounted) setState(() => _busy.remove(group.key));
    }
    if (!mounted) return;
    final choice = await showVendorCancelDialog(
      context,
      orders: open,
      customerName: group.customerName,
      sameItemOthers: others,
    );
    if (choice == null || !mounted) return;
    await _act(
      group.key,
      what: "Couldn't cancel the order.",
      cancel: true,
      () async {
        final done = await _repository.cancel(
          open.first.id,
          reason: choice.reason,
          wholeGroup: group.isGroup,
          alsoSameItem: choice.alsoSameItem,
        );
        return cancelledMessage(done);
      },
    );
  }

  // Cancel All: every open order to collect today, after the reason.
  Future<void> _cancelAll() async {
    final summary = _summary;
    if (summary == null || summary.toCollect == 0) return;
    final choice = await showCancelAllTodayDialog(
      context,
      count: summary.toCollect,
      items: TodaySummaryCard.toPrepare(summary),
      paidByCard: summary.paidByCard,
    );
    if (choice == null || !mounted) return;
    await _cancelAllFor(choice);
  }

  Future<void> _cancelAllFor(VendorCancelChoice choice) async {
    setState(() => _cancellingAll = true);
    try {
      final done = await _repository.cancelAllToday(
        reason: choice.reason,
        listingId: widget.listingId,
      );
      if (!mounted) return;
      _say(
        done.isEmpty ? 'Nothing was left to cancel.' : cancelledMessage(done),
      );
    } on ApiException catch (e) {
      if (mounted) {
        _failed(
          "Couldn't cancel the orders.",
          e,
          () => _cancelAllFor(choice),
          cancel: true,
        );
      }
    } finally {
      if (mounted) setState(() => _cancellingAll = false);
    }
    if (mounted) await _load(silent: true, animate: true);
  }

  Future<void> _confirmAll() async {
    setState(() => _confirmingAll = true);
    try {
      final done = await _repository.confirmAll(listingId: widget.listingId);
      if (!mounted) return;
      _say(
        done.isEmpty
            ? 'Nothing was waiting to be confirmed.'
            : done.length == 1
            ? '1 order confirmed.'
            : '${done.length} orders confirmed.',
      );
    } on ApiException catch (e) {
      if (mounted) _failed("Couldn't confirm the orders.", e, _confirmAll);
    } finally {
      if (mounted) setState(() => _confirmingAll = false);
    }
    if (mounted) await _load(silent: true, animate: true);
  }

  DateTime _bucketDate(OrderGroup group) => _tab == VendorOrderTab.upcoming
      ? group.firstPickup
      : (group.placedAt ?? group.firstPickup);

  bool _headerNamesPlacedDay(String bucket, OrderGroup group) {
    final placed = group.placedAt;
    if (placed == null) return true;
    final header = _bucketDate(group);
    return const {'Today', 'Yesterday', 'Tomorrow'}.contains(bucket) &&
        placed.year == header.year &&
        placed.month == header.month &&
        placed.day == header.day;
  }

  List<(String, List<OrderGroup>)> _dateRuns(
    List<OrderGroup> groups,
    DateTime now,
  ) {
    final runs = <(String, List<OrderGroup>)>[];
    for (final group in groups) {
      final bucket = dateBucketLabel(_bucketDate(group), now);
      if (runs.isNotEmpty && runs.last.$1 == bucket) {
        runs.last.$2.add(group);
      } else {
        runs.add((bucket, [group]));
      }
    }
    return runs;
  }

  Set<String> _arrivals(
    List<OrderGroup> before,
    List<OrderGroup> after,
    DateTime now,
  ) {
    final cards = {for (final group in before) group.key};
    final days = {for (final (day, _) in _dateRuns(before, now)) day};
    return {
      for (final group in after)
        if (!cards.contains(group.key)) 'card:${group.key}',
      for (final (day, _) in _dateRuns(after, now))
        if (!days.contains(day)) 'day:$day',
    };
  }

  Widget _appear(String id, Widget child) => PresenceTransition(
    key: ValueKey('appear-$id'),
    visible: true,
    enter: _arriving.contains(id),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : TodaySummaryCard.change,
    onGone: () {},
    child: child,
  );

  List<Widget> _cards(List<OrderGroup> groups, DateTime now) {
    final widgets = <Widget>[];
    for (final (bucket, run) in _dateRuns(groups, now)) {
      final runKey = run.first.key;
      widgets.add(
        _appear(
          'day:$bucket',
          OrderDateHeader(key: ValueKey('vendor-date-$runKey'), label: bucket),
        ),
      );
      final collapsed =
          collapsibleDateBuckets.contains(bucket) &&
          !_expandedGroups.contains(runKey) &&
          run.length > _collapsedShown;
      for (final group in collapsed ? run.take(_collapsedShown) : run) {
        widgets.add(
          _appear(
            'card:${group.key}',
            VendorOrderCard(
              key: ValueKey('vendor-order-${group.key}'),
              group: group,
              now: now,
              busy: _busy.contains(group.key),
              showPlacedDate: !_headerNamesPlacedDay(bucket, group),
              animate: _animateCards,
              onOpen: () => _open(group),
              onConfirm: () => _confirm(group),
              onCancel: () => _cancel(group),
            ),
          ),
        );
      }
      if (collapsed) {
        widgets.add(
          OrderGroupSummary(
            key: ValueKey('vendor-bucket-$runKey'),
            count: run.length - _collapsedShown,
            more: true,
            onTap: () => setState(() => _expandedGroups.add(runKey)),
          ),
        );
      }
    }
    return widgets;
  }

  // Picking or clearing an item replaces this page (the router builds a new
  // one for the new address). Doing that inside a chip's tap left the chip
  // finishing its tap on a page already gone, which showed Flutter's red
  // "deactivated widget's ancestor" screen, so the switch waits until the
  // tap has finished.
  void _afterTap(void Function(BuildContext context) go) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) go(context);
    });
  }

  void _clearFilter() {
    final clear = widget.onClearFilter;
    if (clear != null) _afterTap(clear);
  }

  // Lists the stall's items; picking one shows only its orders.
  Future<void> _pickItem() async {
    final pick = widget.onPickItem;
    if (pick == null) return;
    // Read now: the list must not look this page up again while it closes.
    final load = _repository.fetchItems;
    final chosen = await _inSheet(
      () => showModalBottomSheet<(String, String)>(
        context: context,
        // Above the nav bar, like every sheet opened from a tab.
        useRootNavigator: true,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (sheet) =>
            _ItemPickerSheet(load: load, selectedId: widget.listingId),
      ),
    );
    if (chosen == null || !mounted) return;
    if (identical(chosen, allItemsChoice)) {
      if (widget.listingId != null) _clearFilter();
      return;
    }
    _afterTap((context) => pick(context, chosen.$1, chosen.$2));
  }

  // The item filter and the tabs on one line that scrolls sideways.
  Widget _tabChips() {
    final loaded = _groups;
    final name =
        widget.listingName ??
        (loaded != null && loaded.isNotEmpty
            ? loaded.first.first.itemName
            : null);
    final clear = widget.onClearFilter;
    return ChipRow(
      key: const ValueKey('vendor-order-tabs'),
      padding: EdgeInsets.zero,
      children: [
        if (widget.listingId == null && widget.onPickItem != null)
          ActionChip(
            key: const ValueKey('vendor-order-items'),
            avatar: const Icon(Icons.filter_list),
            label: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('All Items'),
                Icon(
                  Icons.arrow_drop_down,
                  size: LargeText.buttonIcon(context),
                ),
              ],
            ),
            onPressed: _pickItem,
          ),
        if (widget.listingId != null)
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.6,
            ),
            child: InputChip(
              key: const ValueKey('vendor-order-filter'),
              avatar: const Icon(Icons.filter_list),
              label: Text(
                name ?? 'One Item',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              selected: true,
              showCheckmark: false,
              deleteButtonTooltipMessage: 'Show All Items',
              onDeleted: clear == null ? null : _clearFilter,
              onPressed: clear == null ? null : _clearFilter,
            ),
          ),
        for (final tab in VendorOrderTab.values)
          OpenInView(
            active: _tab == tab,
            child: ChoiceChip(
              key: ValueKey('vendor-order-tab-${tab.name}'),
              label: Text(tab.label),
              selected: _tab == tab,
              onSelected: (_) => _showTab(tab),
            ),
          ),
      ],
    );
  }

  // The message for a tab with no orders.
  Widget _empty(BuildContext context) {
    final theme = Theme.of(context);
    final (title, caption) = VendorOrdersPage.emptyText[_tab]!;
    return Padding(
      key: const ValueKey('vendor-orders-empty'),
      padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.md),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(
            Icons.receipt_long_outlined,
            size: LargeText.isLarge(context) ? 40 : 56,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            caption,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _body(BuildContext context, List<OrderGroup> groups) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    _watchNewTags(groups, now);
    return [
      // The first order arriving opens the list while the empty message
      // below closes; the last one leaving does the reverse.
      SizeFadeSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : SizeFadeSwitcher.standard,
        child: groups.isEmpty
            ? const SizedBox(
                key: ValueKey('vendor-orders-no-list'),
                width: double.infinity,
              )
            : Column(
                key: const ValueKey('vendor-orders-list'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _cards(groups, now),
              ),
      ),
      if (_loadingMore)
        const Padding(
          padding: EdgeInsets.all(AppSpacing.md),
          child: Center(child: CircularProgressIndicator()),
        ),
      if (_loadMoreError != null)
        Column(
          children: [
            Text(
              _loadMoreError!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textMuted,
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _loadMore,
              child: const Text('Try Again', textAlign: TextAlign.center),
            ),
          ],
        ),
    ];
  }

  void _watchPushes() {
    final version = context.select<NotificationsController?, int>(
      (controller) => controller?.ordersVersion ?? 0,
    );
    final seen = _seenVersion;
    _seenVersion = version;
    if (seen != null && seen != version) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refresh(animate: true);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    _watchPushes();
    final theme = Theme.of(context);
    final navBar = MediaQuery.paddingOf(context).bottom;
    final summary = _summary;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    // The summary opens and fades in once it first loads, rather than
    // pushing the orders down in one jump. After that the card animates its
    // own lines, and closes while there is nothing to collect or confirm.
    final summaryBox = summary == null
        ? const SizedBox(width: double.infinity)
        : PresenceTransition(
            key: _summaryKey,
            visible: summary.hasOrders,
            enter: _summaryIntro && !reduceMotion,
            duration: reduceMotion ? Duration.zero : TodaySummaryCard.change,
            onGone: () {},
            child: Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: TodaySummaryCard(
                summary: summary,
                animate: _animateSummary,
                busy: _confirmingAll || _cancellingAll,
                onConfirmAll: _confirmAll,
                onCancelAll: _cancelAll,
                onShowPrepare: _showPrepare,
              ),
            ),
          );

    final groups = _groups;
    final error = _error;
    // Nothing loaded: the spinner or the error centres in the room left
    // above the nav bar. After a failure the tab's caption and today's
    // summary step aside, so Try Again shows without scrolling.
    final failed = groups == null && error != null;
    const side = EdgeInsets.symmetric(horizontal: AppSpacing.md);
    final duration = reduceMotion ? Duration.zero : SizeFadeSwitcher.standard;
    final top = [
      // Scan QR on the title's line: only its icon when the title
      // needs the room.
      HeadingWithAction(
        title: 'All Orders',
        style: theme.textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.w800,
        ),
        label: 'Scan QR',
        button: OutlinedButton.icon(
          key: const ValueKey('vendor-scan-qr'),
          onPressed: _scan,
          // The theme's buttons are full width; this one fits
          // its label.
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          ),
          icon: LargeText.buttonLead(
            context,
            const Icon(Icons.qr_code_scanner),
          ),
          label: const Text('Scan QR', textAlign: TextAlign.center),
        ),
        iconButton: IconButton.outlined(
          key: const ValueKey('vendor-scan-qr'),
          tooltip: 'Scan QR',
          onPressed: _scan,
          style: IconButton.styleFrom(
            minimumSize: const Size(48, 48),
            foregroundColor: theme.colorScheme.primary,
          ),
          icon: const Icon(Icons.qr_code_scanner),
        ),
      ),
      SizeFadeSwitcher(
        duration: duration,
        child: failed
            ? const SizedBox(
                key: ValueKey('vendor-order-no-subtitle'),
                width: double.infinity,
              )
            : Padding(
                key: const ValueKey('vendor-order-subtitle'),
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: AnimatedSwitcher(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.centerLeft,
                    children: [...previous, ?current],
                  ),
                  child: Text(
                    VendorOrdersPage.subtitleText[_tab]!,
                    key: ValueKey('vendor-order-subtitle-${_tab.name}'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ),
      ),
      const SizedBox(height: AppSpacing.md),
      _tabChips(),
      const SizedBox(height: AppSpacing.sm),
      if (!failed) summaryBox,
    ];

    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: () => _load(animate: true),
          child: CustomScrollView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: side.copyWith(
                  top: MediaQuery.paddingOf(context).top + AppSpacing.md,
                ),
                sliver: SliverList.list(children: top),
              ),
              if (groups == null)
                // Clear of the nav bar's soft edge too.
                SliverStateArea(
                  padding: side.copyWith(bottom: _fade - AppSpacing.md),
                  child: error == null
                      ? const CircularProgressIndicator()
                      : LoadError(
                          title: "Couldn't load your orders",
                          message: error,
                          onRetry: _retry,
                        ),
                )
              else ...[
                SliverPadding(
                  padding: side,
                  sliver: SliverList.list(children: _body(context, groups)),
                ),
                // Centred in the room left above the nav bar.
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: side.copyWith(
                      bottom: navBar + _fade + AppSpacing.md,
                    ),
                    child: Center(
                      child: SizeFadeSwitcher(
                        duration: duration,
                        child: groups.isEmpty
                            ? _empty(context)
                            : const SizedBox(
                                key: ValueKey('vendor-orders-not-empty'),
                                width: double.infinity,
                              ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        // Hides what scrolls behind the nav bar, with a soft edge above it.
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: navBar + _fade,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppColors.page.withValues(alpha: 0),
                    AppColors.page,
                    AppColors.page,
                  ],
                  stops: [0, _fade / (navBar + _fade), 1],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// The picker's "All Items" row.
const (String, String) allItemsChoice = ('', 'All Items');

// "Show Orders For": the stall's items to filter the Orders tab by.
class _ItemPickerSheet extends StatefulWidget {
  const _ItemPickerSheet({required this.load, this.selectedId});

  final Future<List<(String, String)>> Function() load;
  // The item shown now, or null for all items.
  final String? selectedId;

  @override
  State<_ItemPickerSheet> createState() => _ItemPickerSheetState();
}

class _ItemPickerSheetState extends State<_ItemPickerSheet> {
  List<(String, String)>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final items = await widget.load();
      if (mounted) setState(() => _items = items);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = _items;
    final error = _error;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Column(
          key: const ValueKey('vendor-order-item-picker'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHeading('Show Orders For'),
            if (error != null)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: LoadError(message: error, onRetry: _load),
              )
            else if (items == null)
              const Padding(
                padding: EdgeInsets.all(AppSpacing.lg),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Text(
                  'You have no items yet.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
              )
            else
              Flexible(
                child: ScrollEdgeFade(
                  maskKey: const ValueKey('vendor-order-item-picker-fade'),
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    children: [
                      ListTile(
                        key: const ValueKey('vendor-order-item-option-all'),
                        leading: const Icon(Icons.select_all),
                        title: const Text('All Items'),
                        trailing: widget.selectedId == null
                            ? Icon(
                                Icons.check,
                                color: theme.colorScheme.primary,
                              )
                            : null,
                        selected: widget.selectedId == null,
                        onTap: () => Navigator.pop(context, allItemsChoice),
                      ),
                      for (final (id, name) in items)
                        ListTile(
                          key: ValueKey('vendor-order-item-option-$id'),
                          leading: const Icon(Icons.shopping_bag_outlined),
                          title: Text(
                            name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: widget.selectedId == id
                              ? Icon(
                                  Icons.check,
                                  color: theme.colorScheme.primary,
                                )
                              : null,
                          selected: widget.selectedId == id,
                          onTap: () => Navigator.pop(context, (id, name)),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
