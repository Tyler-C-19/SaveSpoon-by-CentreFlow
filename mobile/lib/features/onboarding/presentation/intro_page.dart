import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/network/api_client.dart';
import '../../../core/routing/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/large_text.dart';
import '../../../core/utils/text_breaks.dart';
import '../../../core/widgets/first_line_icon.dart';
import '../../../core/widgets/app_button.dart';
import '../../../core/widgets/dialog_buttons.dart';
import '../../../core/widgets/error_text.dart';
import '../../../core/widgets/option_grid.dart';
import '../../../core/widgets/scroll_edge_fade.dart';
import '../../../core/widgets/switch_row.dart';
import '../../listings/domain/listing.dart';
import '../../map/data/position_source.dart';
import '../../map/presentation/providers/user_location_provider.dart';
import '../../notifications/presentation/providers/notifications_controller.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/domain/food_prefs.dart';
import '../../profile/presentation/pages/food_prefs_page.dart'
    show AllergenChip, FoodPrefsNotes;
import '../../seller_profile/data/vendor_repository.dart';
import '../../seller_profile/domain/vendor_profile.dart';
import '../../seller_profile/domain/verification.dart';
import '../../seller_profile/presentation/widgets/profile_banner.dart'
    show showDescriptionSheet;

const String introSlogan = "Great food isn't wasted.\nNeither is your money.";

// Three swipeable pages after the first sign-in on a phone, written for the
// account's role. Skip on every page; [onDone] runs once it ends, with the
// page to open after the tour when a step's button was used.
class IntroPage extends StatefulWidget {
  const IntroPage({super.key, required this.role, required this.onDone});

  final String role;
  final void Function([String? openAfter]) onDone;

  static const int pageCount = 3;

  @override
  State<IntroPage> createState() => _IntroPageState();
}

class _IntroPageState extends State<IntroPage> {
  final PageController _pages = PageController();
  int _index = 0;
  bool _done = false;

  bool get _vendor => widget.role == 'vendor';

  void _finish([String? openAfter]) {
    if (_done) return;
    _done = true;
    widget.onDone(openAfter);
  }

  Future<void> _goTo(int index) async {
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(index);
      return;
    }
    await _pages.animateToPage(
      index,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  void _next() {
    if (_index >= IntroPage.pageCount - 1) {
      _finish();
    } else {
      _goTo(_index + 1);
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = _vendor
        ? [
            _Welcome(
              title: "Sell What's Left Today",
              body:
                  "List food you made today that hasn't sold. Students order "
                  'it for less and collect it at your stall in your pickup '
                  'window.',
              onNext: _next,
            ),
            _VendorNotifications(onNext: _next, shown: _index == 1),
            _StallChecklist(onDone: _finish),
          ]
        : [
            _Welcome(
              title: introSlogan,
              body:
                  "Campus stalls list food they made today but haven't sold "
                  'yet. Order it for less and collect it at the stall.',
              onNext: _next,
            ),
            _CustomerPermissions(onNext: _next),
            _FoodPrefsStep(onDone: _finish),
          ];
    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _index > 0) _goTo(_index - 1);
      },
      child: Scaffold(
        key: const ValueKey('intro-page'),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                child: Row(
                  children: [
                    // Back fades in as page 1 slides away.
                    AnimatedBuilder(
                      animation: _pages,
                      builder: (context, child) {
                        final page = _pages.hasClients
                            ? (_pages.page ?? _index.toDouble())
                            : _index.toDouble();
                        final shown = page.clamp(0.0, 1.0);
                        if (shown == 0) return const SizedBox.shrink();
                        return Opacity(opacity: shown, child: child);
                      },
                      child: TextButton(
                        key: const ValueKey('intro-back'),
                        onPressed: () => _goTo(_index - 1),
                        child: const Text('Back'),
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      key: const ValueKey('intro-skip'),
                      onPressed: _finish,
                      child: const Text('Skip'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: PageView(
                  key: const ValueKey('intro-pages'),
                  controller: _pages,
                  // The next page is built ahead, so it's ready (and its
                  // data loaded) before it slides in.
                  allowImplicitScrolling: true,
                  onPageChanged: (index) => setState(() => _index = index),
                  children: pages,
                ),
              ),
              _Dots(index: _index, count: IntroPage.pageCount),
              const SizedBox(height: AppSpacing.sm),
            ],
          ),
        ),
      ),
    );
  }
}

class _Dots extends StatelessWidget {
  const _Dots({required this.index, required this.count});

  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Page ${index + 1} of $count',
      excludeSemantics: true,
      child: Row(
        key: const ValueKey('intro-dots'),
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: i == index ? 20 : 8,
              height: 8,
              decoration: BoxDecoration(
                color: i == index ? colors.primary : colors.outlineVariant,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
        ],
      ),
    );
  }
}

// A page: a picture, a heading and its words, then [content], scrolling when
// the text is large; [buttons] stay at the bottom. The picture sits at the
// same height on every page, so it doesn't jump while swiping.
class _IntroBody extends StatelessWidget {
  const _IntroBody({
    required this.title,
    this.body,
    required this.picture,
    this.content = const [],
    required this.buttons,
  });

  final String title;
  final String? body;
  final Widget picture;
  final List<Widget> content;
  final List<Widget> buttons;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final body = this.body;
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => ScrollEdgeFade(
              child: SingleChildScrollView(
                // Each page keeps its own place, so a page never opens
                // scrolled to where another page was left.
                key: PageStorageKey<String>('intro-scroll-$title'),
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  // Little room above the picture on short screens, so the
                  // page's own content starts on screen.
                  ((MediaQuery.sizeOf(context).height - 560) * 0.2).clamp(
                    AppSpacing.md,
                    96.0,
                  ),
                  AppSpacing.lg,
                  AppSpacing.md,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(child: picture),
                    if (_Picture.fits(context))
                      const SizedBox(height: AppSpacing.lg),
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (body != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        body,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                    ...content,
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.lg,
            AppSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < buttons.length; i++) ...[
                if (i > 0) const SizedBox(height: AppSpacing.xs),
                buttons[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// A round picture that shrinks as the text grows, so the words keep the room.
// On short phones at larger text, and narrow ones at the largest, it gives
// the room up entirely.
class _Picture extends StatelessWidget {
  const _Picture({this.icon, this.moveIcon});

  final IconData? icon;
  final Widget Function(Widget icon)? moveIcon;

  static bool fits(BuildContext context) {
    final scale = LargeText.scaleOf(context);
    final screen = MediaQuery.sizeOf(context);
    return !(scale >= 1.3 && screen.height < 700) &&
        !(scale >= 1.8 && screen.width <= 360);
  }

  @override
  Widget build(BuildContext context) {
    final scale = LargeText.scaleOf(context);
    final screen = MediaQuery.sizeOf(context);
    if (!fits(context)) return const SizedBox.shrink();
    final short = screen.height < 700;
    final size = scale >= 1.8
        ? 56.0
        : short || scale >= 1.5
        ? 72.0
        : scale >= 1.3
        ? 88.0
        : 104.0;
    final colors = Theme.of(context).colorScheme;
    final icon = this.icon;
    return ExcludeSemantics(
      child: Container(
        key: const ValueKey('intro-picture'),
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.primaryContainer,
          shape: BoxShape.circle,
        ),
        child: icon == null
            ? Image.asset(
                'assets/images/mark.png',
                width: size * 0.6,
                height: size * 0.6,
              )
            : (moveIcon ?? (icon) => icon)(
                Icon(icon, size: size * 0.45, color: colors.primary),
              ),
      ),
    );
  }
}

// The bell picture, swinging side to side once when [ring] first turns on.
class _RingingBell extends StatefulWidget {
  const _RingingBell({required this.ring});

  final bool ring;

  @override
  State<_RingingBell> createState() => _RingingBellState();
}

class _RingingBellState extends State<_RingingBell>
    with SingleTickerProviderStateMixin {
  late final AnimationController _swing = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  bool _rung = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _ringOnce());
  }

  @override
  void didUpdateWidget(_RingingBell oldWidget) {
    super.didUpdateWidget(oldWidget);
    _ringOnce();
  }

  void _ringOnce() {
    if (!mounted || !widget.ring || _rung) return;
    _rung = true;
    if (MediaQuery.disableAnimationsOf(context)) return;
    _swing.forward(from: 0);
  }

  @override
  void dispose() {
    _swing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _Picture(
      icon: Icons.notifications_outlined,
      moveIcon: (icon) => AnimatedBuilder(
        animation: _swing,
        builder: (context, child) {
          final t = _swing.value;
          // Three swings that die away, pivoting near the top of the bell.
          final angle = _swing.isAnimating
              ? math.sin(t * math.pi * 6) * (1 - t) * 0.35
              : 0.0;
          return Transform.rotate(
            angle: angle,
            alignment: const Alignment(0, -0.7),
            child: child,
          );
        },
        child: icon,
      ),
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({
    required this.title,
    required this.body,
    required this.onNext,
  });

  final String title;
  final String body;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return _IntroBody(
      picture: const _Picture(),
      title: title,
      body: body,
      buttons: [
        AppButton(
          key: const ValueKey('intro-next'),
          label: 'Next',
          onPressed: onNext,
        ),
      ],
    );
  }
}

enum _Ask { notAsked, allowed, off }

// Location and notifications, each explained before Android asks.
class _CustomerPermissions extends StatefulWidget {
  const _CustomerPermissions({required this.onNext});

  final VoidCallback onNext;

  @override
  State<_CustomerPermissions> createState() => _CustomerPermissionsState();
}

class _CustomerPermissionsState extends State<_CustomerPermissions> {
  bool _askedLocation = false;
  bool _askedNotifications = false;

  @override
  void initState() {
    super.initState();
    context.read<UserLocationProvider?>()?.refreshIfAllowed();
  }

  Future<void> _allowLocation(UserLocationProvider location) async {
    await location.askPermission();
    if (mounted) setState(() => _askedLocation = true);
  }

  Future<void> _allowNotifications(NotificationsController controller) async {
    await controller.askFromIntro();
    if (mounted) setState(() => _askedNotifications = true);
  }

  @override
  Widget build(BuildContext context) {
    final location = context.watch<UserLocationProvider?>();
    final notifications = context.watch<NotificationsController?>();
    return _IntroBody(
      picture: const _Picture(icon: Icons.verified_user_outlined),
      title: 'Permissions',
      body: 'You can change these any time in ${unbroken('My Profile')}.',
      content: [
        if (location != null) ...[
          SizedBox(
            height: _PermissionCard.tight(context)
                ? AppSpacing.md
                : AppSpacing.lg,
          ),
          _PermissionCard(
            id: 'intro-location',
            icon: Icons.location_on_outlined,
            title: 'Location',
            body:
                'Shows how far each stall is and sorts food by Nearest. '
                'Only used while the app is open.',
            allowLabel: 'Allow Location',
            state: location.access == LocationAccess.allowed
                ? _Ask.allowed
                : _askedLocation
                ? _Ask.off
                : _Ask.notAsked,
            onAllow: () => _allowLocation(location),
            onOpenSettings: location.access == LocationAccess.serviceOff
                ? location.source.openLocationSettings
                : location.source.openAppSettings,
          ),
        ],
        if (notifications != null) ...[
          SizedBox(
            height: _PermissionCard.tight(context)
                ? AppSpacing.sm
                : AppSpacing.md,
          ),
          _PermissionCard(
            id: 'intro-notifications',
            icon: Icons.notifications_outlined,
            title: 'Notifications',
            body:
                'Tells you when your order is ready, or if a stall cancels '
                'it.',
            allowLabel: 'Allow Notifications',
            state: notifications.permitted
                ? _Ask.allowed
                : _askedNotifications
                ? _Ask.off
                : _Ask.notAsked,
            onAllow: () => _allowNotifications(notifications),
            onOpenSettings: notifications.openSettings,
          ),
        ],
      ],
      // Both cards are optional, so one Next goes on either way.
      buttons: [
        AppButton(
          key: const ValueKey('intro-next'),
          label: 'Next',
          onPressed: widget.onNext,
        ),
      ],
    );
  }
}

class _PermissionCard extends StatelessWidget {
  const _PermissionCard({
    super.key,
    required this.id,
    required this.icon,
    required this.title,
    required this.body,
    required this.allowLabel,
    required this.state,
    required this.onAllow,
    required this.onOpenSettings,
  });

  final String id;
  final IconData icon;
  final String title;
  final String body;
  final String allowLabel;
  final _Ask state;
  final VoidCallback onAllow;
  // Android won't ask again once refused; it can be turned on there.
  final VoidCallback onOpenSettings;

  // On short screens the cards are tighter, so more of the second one shows
  // above the page's button.
  static bool tight(BuildContext context) =>
      MediaQuery.sizeOf(context).height < 700;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: AppColors.textMuted,
    );
    final tight = _PermissionCard.tight(context);
    return Container(
      key: ValueKey(id),
      padding: EdgeInsets.all(
        tight ? AppSpacing.sm + AppSpacing.xs : AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, color: colors.primary),
              SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(body, style: muted),
          const SizedBox(height: AppSpacing.sm),
          // The button folds into the tick: both fade, the height glides.
          AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 300),
            switchInCurve: Curves.easeInOutCubic,
            switchOutCurve: Curves.easeInOutCubic,
            layoutBuilder: (current, previous) => Stack(
              alignment: AlignmentDirectional.topStart,
              children: [...previous, ?current],
            ),
            transitionBuilder: (child, animation) => SizeTransition(
              sizeFactor: animation,
              alignment: Alignment.topCenter,
              child: FadeTransition(opacity: animation, child: child),
            ),
            child: switch (state) {
              _Ask.notAsked => OutlinedButton(
                key: ValueKey('$id-allow'),
                style: tight
                    ? OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      )
                    : null,
                onPressed: onAllow,
                child: Text(allowLabel, textAlign: TextAlign.center),
              ),
              _Ask.allowed => _Allowed(key: ValueKey('$id-allowed')),
              _Ask.off => _NotAllowed(
                key: ValueKey('$id-off'),
                id: id,
                onOpenSettings: onOpenSettings,
              ),
            },
          ),
        ],
      ),
    );
  }
}

// Halal Only and allergens to avoid, saved like the Food Preferences page.
class _FoodPrefsStep extends StatefulWidget {
  const _FoodPrefsStep({required this.onDone});

  final VoidCallback onDone;

  @override
  State<_FoodPrefsStep> createState() => _FoodPrefsStepState();
}

class _FoodPrefsStepState extends State<_FoodPrefsStep> {
  FoodPrefs _saved = FoodPrefs.none;
  FoodPrefs _draft = FoodPrefs.none;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repository = context.read<ProfileRepository?>();
    if (repository == null) return;
    try {
      final profile = await repository.fetch();
      if (!mounted || _draft != _saved) return;
      setState(() => _saved = _draft = profile.foodPrefs);
    } on ApiException {
      return;
    }
  }

  void _toggle(String allergen) {
    final avoid = {..._draft.avoid};
    if (!avoid.remove(allergen)) avoid.add(allergen);
    setState(
      () => _draft = FoodPrefs(
        halalOnly: _draft.halalOnly,
        avoid: FoodPrefs.inListOrder(avoid),
      ),
    );
  }

  Future<void> _save() async {
    final repository = context.read<ProfileRepository?>();
    if (_draft == _saved || repository == null) {
      widget.onDone();
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await repository.saveFoodPrefs(_draft);
      if (mounted) widget.onDone();
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );
    return _IntroBody(
      picture: const _Picture(icon: Icons.restaurant_menu),
      title: 'Food You Can Eat',
      body:
          "We'll put matching food first in For You. You can change this "
          'later in Food Preferences.',
      content: [
        const SizedBox(height: AppSpacing.sm),
        const _PoweredByAi(),
        const SizedBox(height: AppSpacing.md),
        SwitchRow(
          switchKey: const ValueKey('intro-halal'),
          title: const Text('Halal Only'),
          subtitle: const Text('Only suggest halal food'),
          value: _draft.halalOnly,
          onChanged: _saving
              ? null
              : (on) => setState(
                  () => _draft = FoodPrefs(halalOnly: on, avoid: _draft.avoid),
                ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Allergens to Avoid',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        OptionGrid(
          labels: [
            for (final allergen in ListingOptions.allergens)
              '${AllergenChip.tickRoom}${allergenLabel(allergen)}',
          ],
          children: [
            for (final allergen in ListingOptions.allergens)
              AllergenChip(
                chipKey: ValueKey('intro-avoid-$allergen'),
                label: allergenLabel(allergen),
                selected: _draft.avoid.contains(allergen),
                onSelected: _saving ? null : () => _toggle(allergen),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        FoodPrefsNotes(
          linkKey: const ValueKey('intro-food-privacy'),
          style: muted,
        ),
        ErrorText(_error),
      ],
      buttons: [
        AppButton(
          key: const ValueKey('intro-save-prefs'),
          label: 'Save and Tour the App',
          isLoading: _saving,
          onPressed: _save,
        ),
        TextButton(
          key: const ValueKey('intro-skip-prefs'),
          onPressed: _saving ? null : widget.onDone,
          child: const Text('Skip for Now', textAlign: TextAlign.center),
        ),
      ],
    );
  }
}

// "Powered by SaveSpoon AI", with the sparkle and green name used on
// For You.
class _PoweredByAi extends StatelessWidget {
  const _PoweredByAi();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final green = theme.colorScheme.primary;
    return Text.rich(
      key: const ValueKey('intro-powered-by-ai'),
      textAlign: TextAlign.center,
      TextSpan(
        style: theme.textTheme.bodyMedium?.copyWith(
          color: AppColors.textMuted,
          fontWeight: FontWeight.w600,
        ),
        children: [
          const TextSpan(text: 'Powered by '),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.only(right: 2),
              child: Icon(
                Icons.auto_awesome,
                size: LargeText.buttonIcon(context, 16),
                color: green,
              ),
            ),
          ),
          TextSpan(
            text: unbroken('SaveSpoon AI'),
            style: TextStyle(color: green, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

// Two buttons folding into one (or back) at the bottom of a page, rather
// than swapping in one frame. [child] is keyed by its layout.
class _FoldButtons extends StatelessWidget {
  const _FoldButtons({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 300),
      switchInCurve: Curves.easeInOutCubic,
      switchOutCurve: Curves.easeInOutCubic,
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.bottomCenter,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, animation) => SizeTransition(
        sizeFactor: animation,
        alignment: Alignment.bottomCenter,
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: child,
    );
  }
}

// Scrolls the page (not the swiping pages around it) so [key]'s widget is
// fully on screen above the buttons.
Future<void> _bringIntoView(GlobalKey key, Duration duration) async {
  final target = key.currentContext;
  if (target == null || !target.mounted) return;
  final box = target.findRenderObject();
  final scrollable = Scrollable.maybeOf(target);
  if (box == null || scrollable == null) return;
  await scrollable.position.ensureVisible(
    box,
    alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    duration: duration,
    curve: Curves.easeInOutCubic,
  );
}

class _VendorNotifications extends StatefulWidget {
  const _VendorNotifications({required this.onNext, required this.shown});

  final VoidCallback onNext;
  // Rings the bell the first time the page is on screen.
  final bool shown;

  @override
  State<_VendorNotifications> createState() => _VendorNotificationsState();
}

class _VendorNotificationsState extends State<_VendorNotifications> {
  // Asked (or Not Now) and still off: the page stays to say where to turn
  // them on later, then Next moves on.
  bool _answered = false;
  final GlobalKey _card = GlobalKey();

  Future<void> _answer(Future<Object?> Function() ask) async {
    await ask();
    if (!mounted) return;
    final controller = context.read<NotificationsController?>();
    if (controller == null || controller.permitted) {
      widget.onNext();
    } else {
      setState(() => _answered = true);
      // Once the card has folded in, it's brought up into view above Next.
      final fold = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 300);
      await Future<void>.delayed(fold);
      if (mounted) await _bringIntoView(_card, fold);
    }
  }

  @override
  Widget build(BuildContext context) {
    final notifications = context.watch<NotificationsController?>();
    final allowed = notifications == null || notifications.permitted;
    final off = !allowed && _answered;
    return _IntroBody(
      picture: _RingingBell(ring: widget.shown),
      title: "Don't Miss an Order",
      body:
          'Notifications tell you the moment someone orders, and remind you '
          'when pickup time starts.',
      content: [
        AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 300),
          transitionBuilder: (child, animation) => SizeTransition(
            sizeFactor: animation,
            alignment: Alignment.topCenter,
            child: FadeTransition(opacity: animation, child: child),
          ),
          // Once answered, the same card as the customer's Permissions page,
          // showing Not allowed (with Open Settings) or Allowed.
          child: _answered && notifications != null
              ? Padding(
                  key: const ValueKey('intro-notifications-answered'),
                  padding: const EdgeInsets.only(top: AppSpacing.lg),
                  child: _PermissionCard(
                    key: _card,
                    id: 'intro-notifications',
                    icon: Icons.notifications_outlined,
                    title: 'Notifications',
                    body: 'New orders and pickup reminders on this phone.',
                    allowLabel: 'Allow Notifications',
                    state: allowed ? _Ask.allowed : _Ask.off,
                    onAllow: () => _answer(notifications.askFromIntro),
                    onOpenSettings: notifications.openSettings,
                  ),
                )
              : const SizedBox(key: ValueKey('intro-notifications-asked')),
        ),
      ],
      buttons: [
        _FoldButtons(
          child: allowed || off
              ? AppButton(
                  key: const ValueKey('intro-next'),
                  label: 'Next',
                  onPressed: widget.onNext,
                )
              : Column(
                  key: const ValueKey('intro-notification-choice'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppButton(
                      key: const ValueKey('intro-allow-notifications'),
                      label: 'Allow Notifications',
                      onPressed: () => _answer(notifications.askFromIntro),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    TextButton(
                      key: const ValueKey('intro-not-now'),
                      onPressed: () => _answer(notifications.skipAsk),
                      child: const Text('Not Now', textAlign: TextAlign.center),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

// A green tick with "Allowed".
class _Allowed extends StatelessWidget {
  const _Allowed({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final words = Text(
      'Allowed',
      style: theme.textTheme.bodyLarge?.copyWith(
        color: colors.primary,
        fontWeight: FontWeight.w700,
      ),
    );
    return Row(
      children: [
        Icon(Icons.check_circle, color: colors.primary),
        SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
        Expanded(child: words),
      ],
    );
  }
}

// Refused: says so, with the way to turn it on in the phone's Settings.
// The button goes under the words when they don't fit beside it.
class _NotAllowed extends StatelessWidget {
  const _NotAllowed({
    super.key,
    required this.id,
    required this.onOpenSettings,
  });

  final String id;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final words = Text(
      'Not allowed',
      style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w700),
    );
    // Under the words its own words line up with them.
    Widget button({required bool under}) => TextButton(
      key: ValueKey('$id-open-settings'),
      style: under
          ? TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(48, 48),
              alignment: AlignmentDirectional.centerStart,
            )
          : null,
      onPressed: onOpenSettings,
      child: const Text('Open Settings', textAlign: TextAlign.start),
    );
    return LayoutBuilder(
      builder: (context, box) {
        double width(String text, TextStyle? style) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: style),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          final result = painter.width;
          painter.dispose();
          return result;
        }

        // Side by side only while "Not allowed" stays on one line.
        final beside =
            !LargeText.isLarge(context) &&
            width('Not allowed', words.style) +
                    width('Open Settings', DialogButtons.labelStyle(context)) +
                    AppSpacing.lg * 2 <=
                box.maxWidth;
        return beside
            ? Row(
                children: [
                  Expanded(child: words),
                  button(under: false),
                ],
              )
            : SizedBox(
                width: box.maxWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [words, button(under: true)],
                ),
              );
      },
    );
  }
}

// A muted note in a soft box: an icon, a bold lead-in, then the words.
class _InfoNote extends StatelessWidget {
  const _InfoNote({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.color,
  });

  final IconData icon;
  final String title;
  final String body;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FirstLineIcon(
            icon,
            color: color ?? AppColors.textMuted,
            style: theme.textTheme.bodySmall,
          ),
          SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$title. ',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: body),
                ],
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Step {
  const _Step({
    required this.id,
    required this.icon,
    required this.title,
    required this.caption,
    required this.done,
    this.route,
    this.action = '',
    this.inPlace,
  });

  final String id;
  final IconData icon;
  final String title;
  final String caption;
  final bool done;
  // Where its button goes; null when there's nothing to do there yet.
  final String? route;
  final String action;
  // Done right here (a short form, or a switch) instead of opening [route].
  final Future<void> Function()? inPlace;
}

// What's done and what's left before the first sale. The button opens the
// first step still to do over the intro; coming back shows the list again,
// updated.
class _StallChecklist extends StatefulWidget {
  const _StallChecklist({required this.onDone});

  final void Function([String? openAfter]) onDone;

  @override
  State<_StallChecklist> createState() => _StallChecklistState();
}

class _StallChecklistState extends State<_StallChecklist> {
  // The first step still to do, which the main button acts on.
  final GlobalKey _nextRow = GlobalKey();
  bool _listed = false;
  List<_Step>? _steps;
  VerificationStatus? _verification;
  // Kept as they are when Card Payment is switched on.
  VendorProfile? _vendor;
  bool _opening = false;
  bool _saving = false;
  String? _error;

  Future<void> _addDescription() async {
    if (await showDescriptionSheet(context) && mounted) await _load();
  }

  // Card Payment on, keeping every other stall detail as it is.
  Future<void> _turnOnCard() async {
    final vendor = _vendor;
    final repository = context.read<VendorRepository?>();
    if (vendor == null || repository == null || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await repository.updateProfile(
        businessName: vendor.businessName,
        phone: vendor.phone,
        address: vendor.address,
        description: vendor.description,
        pin: vendor.pin,
        placeId: vendor.placeId,
        acceptsCard: true,
      );
      if (mounted) await _load();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _open(String route) async {
    if (_opening) return;
    _opening = true;
    await context.push(route);
    _opening = false;
    if (mounted) await _load();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repository = context.read<ProfileRepository?>();
    var details = false;
    var hasPhotos = false;
    var verification = VerificationStatus.waiting;
    var listings = 0;
    var acceptsCard = false;
    if (repository != null) {
      try {
        final profile = await repository.fetch();
        final summary = await repository.summary();
        final vendor = profile.vendor;
        _vendor = vendor;
        if (vendor != null) {
          details = vendor.description.isNotEmpty;
          hasPhotos = vendor.photos.isNotEmpty;
          verification = vendor.verification;
          acceptsCard = vendor.acceptsCard;
        }
        listings = summary.listingCount;
      } on ApiException {
        // Shown without ticks.
      }
    }
    if (!mounted) return;
    // Vendors often list food before SaveSpoon has checked the stall, so
    // verification is a note under the steps rather than one of them.
    setState(() {
      _verification = verification;
      _steps = [
        _Step(
          id: 'intro-step-description',
          icon: Icons.edit_note,
          title: 'Add a Description',
          caption: 'What you cook and sell, in a line or two',
          done: details,
          action: 'Add a Description',
          inPlace: _addDescription,
        ),
        _Step(
          id: 'intro-step-photos',
          icon: Icons.storefront_outlined,
          title: 'Add Stall Photos',
          caption: 'Your counter, signboard or seating',
          done: hasPhotos,
          route: AppRoutes.vendorStallPhotos,
          action: 'Add Stall Photos',
        ),
        _Step(
          id: 'intro-step-listing',
          icon: Icons.add_circle_outline,
          title: 'Add Your First Listing',
          caption: 'Price, quantity and pickup time',
          done: listings > 0,
          route: AppRoutes.vendorAddListing,
          action: 'Add Your First Listing',
        ),
        _Step(
          id: 'intro-step-card',
          icon: Icons.credit_card,
          title: 'Card Payment',
          caption: 'Let customers pay in the app. Pay at Pickup is always on.',
          done: acceptsCard,
          action: 'Turn On Card Payment',
          inPlace: _turnOnCard,
        ),
      ];
    });
    // Back from a step, the next one is shown, not left under the fade. The
    // first time the list keeps its place, so the picture doesn't move.
    if (!_listed) {
      _listed = true;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final fold = MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 300);
      await Future<void>.delayed(fold);
      if (mounted) await _bringIntoView(_nextRow, fold);
    });
  }

  @override
  Widget build(BuildContext context) {
    final steps = _steps;
    final next = steps
        ?.where(
          (step) => !step.done && (step.route != null || step.inPlace != null),
        )
        .firstOrNull;
    return _IntroBody(
      picture: const _Picture(icon: Icons.storefront_outlined),
      title: 'Set Up Your Stall',
      body: steps != null && steps.every((step) => step.done)
          ? 'Your stall is ready for its first sale.'
          : 'A few steps before your first sale:',
      content: [
        const SizedBox(height: AppSpacing.md),
        // The steps grow in and fade up when they arrive.
        AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 300),
          switchInCurve: Curves.easeInOutCubic,
          switchOutCurve: Curves.easeInOutCubic,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topCenter,
            children: [...previous, ?current],
          ),
          transitionBuilder: (child, animation) => SizeTransition(
            sizeFactor: animation,
            alignment: Alignment.topCenter,
            child: FadeTransition(opacity: animation, child: child),
          ),
          child: steps == null
              ? const Padding(
                  key: ValueKey('intro-steps-loading'),
                  padding: EdgeInsets.all(AppSpacing.lg),
                  child: Center(child: CircularProgressIndicator()),
                )
              : Column(
                  key: const ValueKey('intro-steps'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final step in steps)
                      _StepRow(
                        key: identical(step, next) ? _nextRow : null,
                        step: step,
                      ),
                    if (_verification == VerificationStatus.waiting) ...[
                      const SizedBox(height: AppSpacing.sm),
                      const _VerificationNote(),
                    ],
                    ErrorText(_error),
                  ],
                ),
        ),
      ],
      buttons: [
        _FoldButtons(
          child: steps != null && next == null
              ? AppButton(
                  key: const ValueKey('intro-finish'),
                  label: 'Tour the App',
                  onPressed: widget.onDone,
                )
              : Column(
                  key: const ValueKey('intro-step-choice'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (next == null)
                      const AppButton(
                        key: ValueKey('intro-go-step'),
                        label: 'Next Step',
                        isLoading: true,
                        onPressed: null,
                      )
                    else
                      AppButton(
                        key: const ValueKey('intro-go-step'),
                        // While it works, the button says what it's doing.
                        label: _saving ? 'Turning On...' : next.action,
                        onPressed: _saving
                            ? null
                            : next.inPlace ?? () => _open(next.route!),
                      ),
                    const SizedBox(height: AppSpacing.xs),
                    TextButton(
                      key: const ValueKey('intro-later'),
                      onPressed: _saving ? null : widget.onDone,
                      child: const Text('Later', textAlign: TextAlign.center),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({super.key, required this.step});

  final _Step step;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final titleStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w700,
    );
    final status = AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 300),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(scale: animation, child: child),
      ),
      child: step.done
          ? Icon(
              Icons.check_circle,
              key: ValueKey('${step.id}-done'),
              color: colors.primary,
            )
          : Icon(
              Icons.radio_button_unchecked,
              key: ValueKey('${step.id}-todo'),
              color: colors.outline,
            ),
    );
    return Semantics(
      label: '${step.title}, ${step.done ? 'done' : 'to do'}',
      child: Padding(
        key: ValueKey(step.id),
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: LayoutBuilder(
          builder: (context, box) {
            final icon = LargeText.icon(context, 24);
            final gap = LargeText.gap(context, AppSpacing.sm);
            // The step's own icon gives its room up when a word of the
            // title would otherwise have to split.
            final words = box.maxWidth - icon - gap;
            final withIcon =
                _widestWord(context, step.title, titleStyle) <=
                words - icon - AppSpacing.md;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (withIcon) ...[
                  TwoLineIcon(
                    step.icon,
                    size: 24,
                    color: colors.primary,
                    titleStyle: titleStyle,
                    lineStyle: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(width: AppSpacing.md),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(step.title, style: titleStyle),
                      Text(
                        step.caption,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: gap),
                SizedBox(
                  height: TwoLineIcon.heightOf(
                    context,
                    titleStyle,
                    theme.textTheme.bodyMedium,
                  ),
                  child: Center(child: status),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static double _widestWord(
    BuildContext context,
    String text,
    TextStyle? style,
  ) {
    var widest = 0.0;
    for (final word in text.split(' ')) {
      final painter = TextPainter(
        text: TextSpan(text: word, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return widest;
  }
}

// SaveSpoon checks every new stall, and there is nothing for the vendor to do
// meanwhile.
class _VerificationNote extends StatelessWidget {
  const _VerificationNote();

  @override
  Widget build(BuildContext context) => const _InfoNote(
    key: ValueKey('intro-verification'),
    icon: Icons.hourglass_top,
    color: AppColors.textMuted,
    title: 'Awaiting Verification',
    body:
        'SaveSpoon is checking your stall. Customers see the Verified badge '
        "once it's approved.",
  );
}
