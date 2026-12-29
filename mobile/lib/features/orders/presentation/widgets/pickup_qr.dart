import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr/qr.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/sheet_heading.dart';
import '../../../listings/presentation/widgets/listing_card.dart';
import '../../../notifications/presentation/providers/notifications_controller.dart';
import '../../data/order_repository.dart';
import '../../domain/order.dart';
import '../../domain/pickup_link.dart';
import 'collected_tick.dart';
import 'fold_switcher.dart';
import 'order_text.dart';

// The pickup QR drawn from [data] in the brand green with the SaveSpoon logo
// in the middle, and the light margin scanners need. Error correction H
// (about 30% can be lost) leaves room for the logo.
class PickupQr extends StatelessWidget {
  const PickupQr({super.key, required this.data, required this.size});

  // Modules of light margin around the code (the QR standard asks for 4).
  static const int quietZone = 4;

  // The logo's share of the code's width; it hides about 5% of the modules.
  static const double logoShare = 0.22;

  // The round "SS" mark, without the words and leaves of the full logo.
  static const String markAsset = 'assets/images/mark.png';

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final image = QrImage(
      QrCode(
        payload: QrPayload.fromString(data),
        errorCorrectLevel: QrErrorCorrectLevel.high,
      ),
    );
    final modules = image.moduleCount;
    // Whole modules, so the gap round the logo lines up with the grid.
    var logoModules = (modules * logoShare).round();
    if (logoModules.isEven) logoModules++;
    // Each square is a whole number of screen pixels, so all squares are
    // the same size and no seams or uneven lines show, even while
    // scrolling. The code may come out a few pixels smaller than [size].
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final count = modules + quietZone * 2;
    final cellPixels = (size * ratio / count).floor();
    final cell = (cellPixels < 1 ? 1 : cellPixels) / ratio;
    final logoSize = logoModules * cell;
    return SizedBox.square(
      dimension: cell * count,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(child: ColoredBox(color: colors.surface)),
          RepaintBoundary(
            child: CustomPaint(
              size: Size.square(cell * count),
              painter: _QrPainter(
                image: image,
                dark: colors.primary,
                light: colors.surface,
                hole: logoModules,
                cell: cell,
              ),
            ),
          ),
          SizedBox.square(
            dimension: logoSize,
            child: Padding(
              padding: EdgeInsets.all(cell * 0.6),
              child: Image.asset(
                markAsset,
                key: const ValueKey('pickup-qr-logo'),
                fit: BoxFit.contain,
                excludeFromSemantics: true,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter({
    required this.image,
    required this.dark,
    required this.light,
    required this.hole,
    required this.cell,
  });

  final QrImage image;
  final Color dark;
  final Color light;
  // Modules left blank in the middle for the logo.
  final int hole;
  // One module's width: a whole number of screen pixels.
  final double cell;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = light);
    final modules = image.moduleCount;
    final holeStart = (modules - hole) ~/ 2;
    bool inHole(int i) => i >= holeStart && i < holeStart + hole;
    bool filled(int row, int col) =>
        image.isDark(row, col) && !(inHole(row) && inHole(col));
    // One rectangle per run of dark squares in a row, so fewer edges meet.
    final path = Path();
    for (var row = 0; row < modules; row++) {
      var col = 0;
      while (col < modules) {
        if (!filled(row, col)) {
          col++;
          continue;
        }
        final start = col;
        while (col < modules && filled(row, col)) {
          col++;
        }
        path.addRect(
          Rect.fromLTWH(
            (start + PickupQr.quietZone) * cell,
            (row + PickupQr.quietZone) * cell,
            (col - start) * cell,
            cell,
          ),
        );
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = dark
        ..isAntiAlias = false,
    );
  }

  @override
  bool shouldRepaint(_QrPainter old) =>
      old.image != image ||
      old.dark != dark ||
      old.light != light ||
      old.hole != hole ||
      old.cell != cell;
}

// The QR in a box, with the code typed under it for when scanning fails.
class PickupQrCard extends StatefulWidget {
  const PickupQrCard({
    super.key,
    required this.code,
    required this.stallName,
    this.maxQrSize = 200,
    this.bordered = true,
    this.items = const [],
  });

  final String code;
  final String stallName;
  final double maxQrSize;
  final bool bordered;
  // Every item this QR covers; listed when there is more than one.
  final List<QrItem> items;

  @override
  State<PickupQrCard> createState() => _PickupQrCardState();
}

class _PickupQrCardState extends State<PickupQrCard> {
  final GlobalKey _qrKey = GlobalKey();
  // While the big QR is open or moving, it stands in for this one.
  bool _away = false;

  void _enlarge() {
    final route = showLargePickupQr(
      context,
      widget.code,
      widget.stallName,
      from: _qrKey,
      itemCount: widget.items.length,
    );
    // A new page is not drawn on its first frame, so this QR stays until the
    // big one shows.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && route.isActive) setState(() => _away = true);
    });
    route.animation?.addStatusListener((status) {
      if (status == AnimationStatus.dismissed && mounted) {
        setState(() => _away = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final code = widget.code;
    final maxQrSize = widget.maxQrSize;
    final items = widget.items;
    return Container(
      key: ValueKey('pickup-qr-$code'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: widget.bordered
            ? Border.all(color: colors.outlineVariant)
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            keepLastWords('Show this at ${widget.stallName} when you pick up.'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          LayoutBuilder(
            builder: (context, box) => Center(
              // Tapping the QR enlarges it too, like the button below.
              child: Semantics(
                container: true,
                label: 'Pickup QR code. Code ${spacedPickupCode(code)}',
                hint: 'Double tap to enlarge',
                image: true,
                button: true,
                onTap: _enlarge,
                child: ExcludeSemantics(
                  child: GestureDetector(
                    key: const ValueKey('pickup-qr-tap'),
                    behavior: HitTestBehavior.opaque,
                    onTap: _enlarge,
                    child: Opacity(
                      opacity: _away ? 0 : 1,
                      child: PickupQr(
                        key: _qrKey,
                        data: pickupLink(code),
                        size: box.maxWidth < maxQrSize
                            ? box.maxWidth
                            : maxQrSize,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              spacedPickupCode(code),
              key: const ValueKey('pickup-code'),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: 4,
              ),
            ),
          ),
          Text(
            keepLastWords(
              "If the QR won't scan, the stall can type this code.",
            ),
            key: const ValueKey('pickup-code-help'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Center(
            child: TextButton.icon(
              key: const ValueKey('pickup-qr-enlarge'),
              onPressed: _enlarge,
              icon: LargeText.buttonLead(
                context,
                const Icon(Icons.open_in_full),
              ),
              label: const Text('Enlarge QR', textAlign: TextAlign.center),
            ),
          ),
          if (items.length > 1) PickupQrItems(items: items),
        ],
      ),
    );
  }
}

// "This QR covers 3 items" and the items, so a checkout's cards that share
// one QR are easy to tell apart. Long lists show the first few and a
// View All button.
class PickupQrItems extends StatefulWidget {
  const PickupQrItems({super.key, required this.items});

  static const int shown = 3;

  final List<QrItem> items;

  @override
  State<PickupQrItems> createState() => _PickupQrItemsState();
}

class _PickupQrItemsState extends State<PickupQrItems> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = widget.items;
    final long = items.length > PickupQrItems.shown;
    final visible = _all || !long
        ? items
        : items.take(PickupQrItems.shown).toList();
    return Column(
      key: const ValueKey('pickup-qr-items'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(height: AppSpacing.lg, color: theme.colorScheme.outlineVariant),
        Text(
          'This QR covers ${items.length} items',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        for (final item in visible)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(
              '${item.quantity} x ${item.itemName}',
              style: theme.textTheme.bodyMedium,
            ),
          ),
        if (long)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('pickup-qr-items-more'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(48, 48),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              onPressed: () => setState(() => _all = !_all),
              child: Text(
                _all ? 'Show Less' : 'View All ${items.length} Items',
                textAlign: TextAlign.center,
              ),
            ),
          ),
      ],
    );
  }
}

// The QR as large as the screen allows, for a vendor scanning from further
// away or a dim screen. With [from], the QR grows out of that widget while a
// solid backdrop fades in, and shrinks back into it on close.
ModalRoute<void> showLargePickupQr(
  BuildContext context,
  String code,
  String stallName, {
  GlobalKey? from,
  int itemCount = 1,
}) {
  final duration = MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : LargePickupQrPage.zoom;
  final route = PageRouteBuilder<void>(
    fullscreenDialog: true,
    transitionDuration: duration,
    reverseTransitionDuration: duration,
    pageBuilder: (_, _, _) => LargePickupQrPage(
      code: code,
      stallName: stallName,
      from: from,
      itemCount: itemCount,
    ),
  );
  Navigator.of(context, rootNavigator: true).push(route);
  return route;
}

Rect? _globalRect(GlobalKey? key) {
  final box = key?.currentContext?.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

class LargePickupQrPage extends StatelessWidget {
  const LargePickupQrPage({
    super.key,
    required this.code,
    required this.stallName,
    this.from,
    this.itemCount = 1,
  });

  static const Duration zoom = Duration(milliseconds: 300);

  final String code;
  final String stallName;
  final GlobalKey? from;
  final int itemCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final route = ModalRoute.of(context)?.animation;
    final move = route == null
        ? kAlwaysCompleteAnimation
        : route.drive(CurveTween(curve: Curves.easeInOutCubic));
    // The backdrop is solid before any text shows, and the text is gone
    // before it fades.
    final fill = route == null
        ? kAlwaysCompleteAnimation
        : route.drive(
            CurveTween(
              curve: const Interval(0, 0.6, curve: Curves.easeInOutCubic),
            ),
          );
    final text = route == null
        ? kAlwaysCompleteAnimation
        : route.drive(CurveTween(curve: const Interval(0.6, 1)));
    Rect? source() => _globalRect(from);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: AnimatedBuilder(
        animation: move,
        // Without its small QR to grow from, the whole page fades instead.
        builder: (context, child) =>
            Opacity(opacity: source() == null ? move.value : 1, child: child),
        child: Stack(
          children: [
            Positioned.fill(
              child: FadeTransition(
                opacity: fill,
                child: ColoredBox(color: theme.colorScheme.surface),
              ),
            ),
            _page(theme, move, text, source),
          ],
        ),
      ),
    );
  }

  Widget _page(
    ThemeData theme,
    Animation<double> move,
    Animation<double> text,
    Rect? Function() source,
  ) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: FadeTransition(
          opacity: text,
          child: AppBar(
            systemOverlayStyle: SystemUiOverlayStyle.dark,
            title: const Text(
              'Pickup QR',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final width = box.maxWidth - AppSpacing.md * 2;
            final height = box.maxHeight * 0.65;
            final size = width < height ? width : height;
            return ScrollEdgeFade(
              maskKey: const ValueKey('pickup-qr-large-fade'),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FadeTransition(
                      opacity: text,
                      child: Text(
                        keepLastWords(
                          'Show this at $stallName when you pick up.',
                        ),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyLarge,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Center(
                      child: Semantics(
                        label: 'Pickup QR code. Code ${spacedPickupCode(code)}',
                        image: true,
                        child: _FlyFrom(
                          t: move,
                          source: source,
                          child: PickupQr(
                            key: const ValueKey('pickup-qr-large'),
                            data: pickupLink(code),
                            size: size > 0 ? size : 0,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    FadeTransition(
                      opacity: text,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          spacedPickupCode(code),
                          style: theme.textTheme.displaySmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: 6,
                          ),
                        ),
                      ),
                    ),
                    if (itemCount > 1) ...[
                      const SizedBox(height: AppSpacing.md),
                      FadeTransition(
                        opacity: text,
                        child: Text(
                          'This QR covers $itemCount items',
                          key: const ValueKey('pickup-qr-large-items'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

Rect? _toLocal(RenderBox box, Rect? global) => global == null
    ? null
    : Rect.fromPoints(
        box.globalToLocal(global.topLeft),
        box.globalToLocal(global.bottomRight),
      );

// Paints [child] moved and scaled from [source]'s rect to its own place as
// [t] goes from 0 to 1.
class _FlyFrom extends SingleChildRenderObjectWidget {
  const _FlyFrom({required this.t, required this.source, required super.child});

  final Animation<double> t;
  final Rect? Function() source;

  @override
  _RenderFlyFrom createRenderObject(BuildContext context) =>
      _RenderFlyFrom(t, source);

  @override
  void updateRenderObject(BuildContext context, _RenderFlyFrom render) {
    render
      ..t = t
      ..source = source;
  }
}

class _RenderFlyFrom extends RenderProxyBox {
  _RenderFlyFrom(this._t, this.source);

  Animation<double> _t;
  set t(Animation<double> value) {
    if (value == _t) return;
    if (attached) {
      _t.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _t = value;
    markNeedsPaint();
  }

  Rect? Function() source;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _t.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _t.removeListener(markNeedsPaint);
    super.detach();
  }

  Matrix4? _flight() {
    final t = _t.value;
    if (t >= 1 || size.isEmpty) return null;
    final from = _toLocal(this, source());
    if (from == null) return null;
    final rect = Rect.lerp(from, Offset.zero & size, t)!;
    return Matrix4.translationValues(rect.left, rect.top, 0)..multiply(
      Matrix4.diagonal3Values(
        rect.width / size.width,
        rect.height / size.height,
        1,
      ),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final flight = _flight();
    if (flight == null) {
      super.paint(context, offset);
    } else {
      context.pushTransform(needsCompositing, offset, flight, super.paint);
    }
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final flight = _flight();
    if (flight != null) transform.multiply(flight);
  }
}

// Opens an order's pickup QR over the nav bar. The sheet keeps checking the
// order, so it says so if the order is collected, cancelled or ends while open.
Future<void> showPickupQrSheet(
  BuildContext context,
  Order order, {
  bool shared = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => PickupQrSheet(order: order, shared: shared),
  );
}

class PickupQrSheet extends StatefulWidget {
  const PickupQrSheet({super.key, required this.order, this.shared = false});

  // A backup: an order push updates the sheet at once.
  static const Duration refreshEvery = Duration(seconds: 10);

  final Order order;
  // Other open orders share this QR, so the sheet lists them all instead of
  // naming this one.
  final bool shared;

  @override
  State<PickupQrSheet> createState() => _PickupQrSheetState();
}

class _PickupQrSheetState extends State<PickupQrSheet> {
  late Order _order = widget.order;
  Timer? _timer;
  late final AppLifecycleListener _lifecycle;
  // The last orders push seen, so a new one (the order cancelled or
  // confirmed) updates the sheet at once.
  int? _seenVersion;
  // The sheet's height once its order has loaded: "View All" then scrolls
  // inside it instead of growing it over the page.
  double? _cap;
  bool _measured = false;
  final GlobalKey _contentKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(PickupQrSheet.refreshEvery, (_) => _refresh());
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    // The list's copy doesn't say which other items share the QR.
    _refresh();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final order = await context.read<OrderRepository>().fetchOrder(_order.id);
      if (mounted) setState(() => _order = order);
    } on ApiException {
      // Keep showing the last copy; the next check tries again.
    }
    _measureOnce();
  }

  void _measureOnce() {
    if (_measured || !mounted) return;
    _measured = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final height = _contentKey.currentContext?.size?.height;
      if (mounted && height != null) setState(() => _cap = height);
    });
  }

  void _watchPushes() {
    final version = context.select<NotificationsController?, int>(
      (controller) => controller?.ordersVersion ?? 0,
    );
    final seen = _seenVersion;
    _seenVersion = version;
    if (seen != null && seen != version) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refresh();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final order = _order;
    final code = order.pickupCode;
    final showing = code != null && order.showsPickupQrAt(DateTime.now());
    _watchPushes();
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: _cap ?? double.infinity),
        child: ScrollEdgeFade(
          maskKey: const ValueKey('pickup-qr-sheet-fade'),
          child: SingleChildScrollView(
            key: _contentKey,
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Pickup QR',
                      key: const ValueKey('pickup-qr-sheet-heading'),
                      textAlign: TextAlign.center,
                      style: HeadingStyles.sheet(context),
                    ),
                  ),
                ),
                FoldSwitcher(
                  child: widget.shared || order.qrItems.length > 1
                      ? const SizedBox(key: ValueKey('pickup-qr-sheet-shared'))
                      : Padding(
                          key: const ValueKey('pickup-qr-sheet-item'),
                          padding: const EdgeInsets.only(top: AppSpacing.xs),
                          child: SizedBox(
                            width: double.infinity,
                            child: Text(
                              '${order.itemName} · Quantity:\u00a0${order.quantity}',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                ),
                if (showing)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      keepTimes(
                        'Pickup: ${pickupRangeLabel(context, order.pickupStart, order.pickupEnd)}',
                      ),
                      key: const ValueKey('pickup-qr-sheet-window'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),
                FoldSwitcher(
                  child: showing
                      ? PickupQrCard(
                          code: code,
                          stallName: order.stallName,
                          maxQrSize: 240,
                          bordered: false,
                          items: order.qrItems,
                        )
                      : order.status == 'completed'
                      // The vendor scanned it: a green tick, not the grey
                      // closed note.
                      ? const CollectedTick(
                          key: ValueKey('pickup-qr-collected'),
                        )
                      : _Closed(
                          key: const ValueKey('pickup-qr-closed'),
                          text: closedPickupText(order),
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

// Why an order no longer has a pickup QR.
String closedPickupText(Order order) => switch (order.status) {
  'completed' => 'This order has been collected.',
  'cancelled' => 'This order was cancelled.',
  _ => 'Pickup for this order has ended.',
};

class _Closed extends StatelessWidget {
  const _Closed({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
      child: Column(
        children: [
          Icon(
            Icons.qr_code_2,
            size: LargeText.icon(context, 48),
            color: AppColors.textMuted,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            text,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge,
          ),
        ],
      ),
    );
  }
}
