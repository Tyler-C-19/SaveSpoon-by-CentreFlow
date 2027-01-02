import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../onboarding/presentation/intro_controller.dart';
import '../../../../core/widgets/page_app_bar.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/first_line_icon.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/utils/external_links.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/utils/text_breaks.dart';
import '../../../auth/presentation/pages/account_suspended_page.dart'
    show emailAppFailed, supportEmailUri;
import '../../../listings/presentation/widgets/listing_image.dart';
import '../../../map/presentation/widgets/location_setting.dart';
import '../../../map/presentation/providers/user_location_provider.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../notifications/data/notification_repository.dart';
import '../../../notifications/presentation/providers/notifications_controller.dart';
import '../../../notifications/presentation/widgets/notification_settings_section.dart';
import '../../../seller_profile/data/vendor_repository.dart';
import '../../../seller_profile/domain/verification.dart';
import '../../../seller_profile/presentation/widgets/verification_card.dart';
import '../../../payments/data/card_payments.dart';
import '../../../payments/presentation/widgets/payment_settings_section.dart';
import '../../data/profile_repository.dart';
import '../../domain/user_profile.dart';
import '../../../orders/presentation/widgets/fold_switcher.dart';
import '../widgets/dialog_body.dart';
import '../widgets/profile_avatar.dart';
import '../widgets/profile_heading.dart';
import '../../../seller_profile/presentation/widgets/profile_banner.dart';
import '../../../seller_profile/presentation/widgets/stall_photo_thumbnails.dart';
import '../../../../core/widgets/dialog_buttons.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _scroll = ScrollController();
  UserProfile? _profile;
  String? _error;
  String? _banner;
  int _reloads = 0;
  StreamSubscription<void>? _verification;
  // Whether the verification placeholder was on screen, so the card fades in
  // over it rather than from nothing.
  bool _placeholderShown = false;

  Widget _verificationPlaceholder() {
    _placeholderShown = true;
    return const VerificationCardPlaceholder();
  }

  @override
  void dispose() {
    _verification?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  // A row's value while there is no profile to read it from.
  String get _missingValue => _error == null ? _loadingValue : _failedValue;

  // Try Again and pull to refresh also reload the Notifications section.
  Future<void> _reload() {
    setState(() => _reloads++);
    return _load();
  }

  @override
  void initState() {
    super.initState();
    _load();
    // A verification decision arriving while the app is open shows at once.
    _verification = context
        .read<NotificationsController?>()
        ?.verificationChanges
        .listen((_) => _load());
  }

  // The tab shell turns tickers off for tabs that aren't showing, so this
  // clears the banner once My Profile is left for another tab.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled && _banner != null) {
      _banner = null;
    }
  }

  Future<void> _load() async {
    final auth = context.read<AuthProvider>();
    try {
      final profile = await context.read<ProfileRepository>().fetch();
      if (!mounted) return;
      final url = profile.photoUrl;
      if (url != null && url != _profile?.photoUrl) {
        // Loads the new picture first, so the old one stays until it's ready.
        await precacheImage(
          listingPhotoProvider(url),
          context,
          onError: (_, _) {},
        ).timeout(const Duration(seconds: 10), onTimeout: () {});
        if (!mounted) return;
      }
      setState(() {
        _profile = profile;
        _error = null;
      });
      // Keeps the saved user, and the name and picture shown elsewhere, up to
      // date.
      final saved = auth.user;
      final fresh = profile.user;
      if (saved != null &&
          (saved.name != fresh.name ||
              saved.email != fresh.email ||
              saved.phone != fresh.phone ||
              saved.photoUrl != fresh.photoUrl)) {
        await auth.updateUser(fresh);
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  // The page closes with a message, or a ProfileChange, when something
  // changed. The profile is read again either way, since a lock may have
  // started.
  Future<void> _open(String location, {Object? extra}) async {
    // Leaving My Profile for another page also clears the banner.
    setState(() => _banner = null);
    final result = await context.push<Object?>(location, extra: extra);
    if (!mounted) return;
    final message = switch (result) {
      ProfileChange change => change.message,
      String text => text,
      _ => null,
    };
    // Shown at once, so the old picture isn't seen while the page closes.
    if (result is ProfileChange && result.profile != null) {
      setState(() => _profile = result.profile);
    }
    await _closingFinished();
    if (!mounted) return;
    if (message == null) return _load();
    setState(() => _banner = message);
    if (_scroll.hasClients) {
      unawaited(
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        ),
      );
    }
    await _load();
  }

  // Re-verify: a rejected stall asks to be checked again without changing
  // anything. The result shows in the banner.
  Future<void> _reverify() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        titlePadding: dialogTitlePadding(context),
        contentPadding: dialogContentPadding(context),
        title: const DialogTitle(VerificationText.reverifyTitle),
        content: const DialogBody(child: Text(VerificationText.reverifyBody)),
        actions: dialogActions(
          context,
          secondary: TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel', textAlign: TextAlign.center),
          ),
          primary: FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text(
              VerificationText.reverifyLabel,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    final vendors = context.read<VendorRepository>();
    String message;
    try {
      await vendors.requestReverify();
      message = VerificationText.reverifyDone;
    } on ApiException catch (e) {
      message = e.message;
    }
    if (!mounted) return;
    setState(() => _banner = message);
    await _load();
  }

  // Updating the user refreshes the router, which must wait until the
  // closing page has gone.
  Future<void> _closingFinished() {
    final animation = ModalRoute.of(context)?.secondaryAnimation;
    if (animation == null || animation.isDismissed) return Future.value();
    final done = Completer<void>();
    void listener(AnimationStatus status) {
      if (status != AnimationStatus.dismissed) return;
      animation.removeStatusListener(listener);
      done.complete();
    }

    animation.addStatusListener(listener);
    return done.future;
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = _profile?.user ?? auth.user;
    if (user == null) return const SizedBox.shrink();

    final profile = _profile;
    final role = user.role;
    final textTheme = Theme.of(context).textTheme;
    const gap = SizedBox(height: AppSpacing.md);
    final customerLocation =
        role == 'customer' && context.read<UserLocationProvider?>() != null;
    final locked = profile?.isLocked() ?? false;
    return Scaffold(
      appBar: pageAppBar(context, title: 'My Profile'),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: _reload,
          child: ScrollEdgeFade(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.lg,
                AppSpacing.lg,
              ),
              children: [
                if (role == 'vendor' &&
                    context.read<VendorRepository?>() != null &&
                    profile?.vendor != null)
                  ProfileBanner(
                    // Looks again whenever the saved description changes.
                    key: ValueKey(profile!.vendor!.description),
                    onSaved: _load,
                  ),
                // The banner folds open and closed rather than pushing the page
                // down in one frame.
                FoldSwitcher(
                  child: _banner == null
                      ? const SizedBox(
                          key: ValueKey('profile-banner-none'),
                          width: double.infinity,
                        )
                      : Column(
                          key: ValueKey('profile-banner-$_banner'),
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _ChangeBanner(
                              message: _banner!,
                              onClose: () => setState(() => _banner = null),
                            ),
                            gap,
                          ],
                        ),
                ),
                Center(
                  child: ProfileAvatar(
                    isLoading:
                        profile == null &&
                        _error == null &&
                        user.photoUrl == null,
                    name: user.name,
                    photoUrl: profile == null
                        ? user.photoUrl
                        : profile.photoUrl,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  user.name,
                  key: const ValueKey('profile-name'),
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                // A vendor's verification sits under their name, before the details.
                // Until the profile loads a placeholder keeps its place. The card
                // then fades in over the placeholder.
                if (role == 'vendor' &&
                    (profile?.vendor != null ||
                        (profile == null && _error == null))) ...[
                  Builder(
                    builder: (context) => profile?.vendor == null
                        ? _verificationPlaceholder()
                        : VerificationCard(
                            key: const ValueKey('verification-card'),
                            status: profile!.vendor!.verification,
                            reason: profile.vendor!.verificationReason,
                            reasonCode: profile.vendor!.verificationReasonCode,
                            changedAt: profile.vendor!.verificationChangedAt,
                            fadeFrom: _placeholderShown
                                ? const VerificationCardPlaceholder()
                                : null,
                            onEdit: () => _open(
                              AppRoutes.vendorBusinessEdit,
                              extra: profile.vendor,
                            ),
                            onReverify: _reverify,
                          ),
                  ),
                  gap,
                ],
                if (_error != null) ...[
                  LoadError(
                    title: "Couldn't load your latest details",
                    message: _error!,
                    onRetry: _reload,
                  ),
                  gap,
                ],
                _Section(
                  title: 'Account Details',
                  onEdit: () => _open(AppRoutes.profileEditFor(role)),
                  editLabel: 'Edit account details',
                  children: [
                    _Row(
                      icon: Icons.badge_outlined,
                      label: 'Account type',
                      value: role == 'vendor' ? 'Vendor' : 'Customer',
                    ),
                    _Row(
                      icon: Icons.email_outlined,
                      label: 'Email',
                      value: breakableEmail(user.email),
                      semanticsValue: user.email,
                    ),
                    _Row(
                      icon: Icons.phone_outlined,
                      label: 'Phone',
                      value: user.phone ?? '-',
                    ),
                    if (profile != null && !profile.canChangeEmail)
                      const _Note(
                        "Your email is linked to Google, so it can't be changed "
                        'here.',
                      ),
                  ],
                ),
                gap,
                _Section(
                  title: 'Password',
                  children: [
                    if (profile == null || profile.hasPassword) ...[
                      const _Row(
                        icon: Icons.lock_outline,
                        label: 'Password',
                        value: '••••••••',
                      ),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: profile == null || locked
                              ? null
                              : () => _open(AppRoutes.profilePasswordFor(role)),
                          child: const Text(
                            'Change Password',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                      if (locked) _Note(profile!.lockMessage, isWarning: true),
                    ] else
                      const _Note('Signed in with Google, no password.'),
                  ],
                ),
                if (role == 'customer') ...[
                  gap,
                  _Section(
                    key: const ValueKey('food-prefs-section'),
                    title: 'Food Preferences',
                    onEdit: profile == null
                        ? null
                        : () => _open(
                            AppRoutes.customerProfileFoodPrefs,
                            extra: profile.foodPrefs,
                          ),
                    editLabel: 'Edit food preferences',
                    children: [
                      // Until the profile loads, _missingValue rather than
                      // defaults that may not be the saved choices.
                      _Row(
                        key: const ValueKey('food-prefs-halal-value'),
                        icon: Icons.restaurant_outlined,
                        label: 'Halal only',
                        value: profile == null
                            ? _missingValue
                            : profile.foodPrefs.halalOnly
                            ? 'Yes'
                            : 'No',
                        // Only a change after the page has loaded moves.
                        animateValue: profile != null,
                        muted: profile == null,
                      ),
                      _Row(
                        key: const ValueKey('food-prefs-avoid-value'),
                        icon: Icons.no_food_outlined,
                        label: 'Allergens to avoid',
                        value: profile?.foodPrefs.avoidLabel ?? _missingValue,
                        animateValue: profile != null,
                        muted: profile == null,
                      ),
                    ],
                  ),
                ],
                if (role == 'vendor' && profile?.vendor != null) ...[
                  gap,
                  _Section(
                    title: 'Stall Details',
                    onEdit: () => _open(
                      AppRoutes.vendorBusinessEdit,
                      extra: profile.vendor,
                    ),
                    editLabel: 'Edit stall details',
                    children: [
                      _Row(
                        icon: Icons.storefront_outlined,
                        label: 'Stall name',
                        value: profile!.vendor!.businessName,
                      ),
                      _Row(
                        icon: Icons.phone_outlined,
                        label: 'Contact number',
                        value: profile.vendor!.phone,
                      ),
                      _Row(
                        icon: Icons.location_on_outlined,
                        label: 'Pickup address',
                        value: profile.vendor!.address,
                      ),
                      _Row(
                        icon: Icons.notes_outlined,
                        label: 'Description',
                        value: profile.vendor!.description.isEmpty
                            ? 'None yet'
                            : profile.vendor!.description,
                      ),
                      // Shown like the other details.
                      _Row(
                        key: const ValueKey('vendor-details-payments'),
                        icon: Icons.payments_outlined,
                        label: 'Payment methods',
                        value: profile.vendor!.acceptsCard
                            ? 'Pay at Pickup, Card Payment'
                            : 'Pay at Pickup',
                      ),
                    ],
                  ),
                  gap,
                  _Section(
                    title: 'Stall Photos',
                    onEdit: () => _open(AppRoutes.vendorStallPhotos),
                    editLabel: 'Edit stall photos',
                    children: [
                      if (profile.vendor!.photos.isEmpty)
                        const _Note(
                          'None yet. Add up to 3 photos of your stall for '
                          'customers to see.',
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.only(
                            right: AppSpacing.sm,
                            bottom: AppSpacing.sm,
                          ),
                          child: StallPhotoThumbnails(
                            photos: profile.vendor!.photos,
                            onTap: () => _open(AppRoutes.vendorStallPhotos),
                          ),
                        ),
                    ],
                  ),
                ],
                // Default method and saved cards, for customers on a phone that
                // can take cards. A summary here; the pencil opens the Payment
                // page, like Notifications.
                if (role == 'customer')
                  if (context.read<CardPayments?>() case final payments?) ...[
                    gap,
                    PaymentSummarySection(
                      payments: payments,
                      reloads: _reloads,
                    ),
                  ],
                if (context.read<NotificationRepository?>() != null) ...[
                  gap,
                  NotificationSettingsSection(
                    role: role,
                    onEdit: _open,
                    reloads: _reloads,
                    // Location is the customer's other phone setting, so it
                    // shares the card rather than having one of its own.
                    title: customerLocation
                        ? 'Notifications and Location'
                        : 'Notifications',
                    extra: customerLocation
                        ? const LocationSetting(id: 'profile-location')
                        : null,
                  ),
                ] else if (customerLocation) ...[
                  gap,
                  _Section(
                    title: 'Location',
                    children: const [LocationSetting(id: 'profile-location')],
                  ),
                ],
                gap,
                _Section(
                  title: 'Help',
                  tallContent: true,
                  children: [
                    if (context.read<IntroController?>() case final intro?)
                      _HelpLink(
                        id: 'profile-show-intro',
                        icon: Icons.explore_outlined,
                        label: 'Take the App Tour',
                        onPressed: () {
                          // The tour runs over the tabs, so this page closes.
                          Navigator.of(context).pop();
                          intro.replay();
                        },
                      ),
                    _HelpLink(
                      id: 'profile-contact',
                      icon: Icons.mail_outline,
                      label: 'Contact SaveSpoon',
                      onPressed: () => _email(context, supportEmailUri),
                    ),
                    _HelpLink(
                      id: 'profile-report-problem',
                      icon: Icons.outlined_flag,
                      label: 'Report a Problem',
                      onPressed: () => _email(context, problemReportUri),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                OutlinedButton.icon(
                  key: const ValueKey('profile-log-out'),
                  onPressed: () => confirmLogOut(context, auth.logout),
                  icon: LargeText.buttonLead(context, const Icon(Icons.logout)),
                  label: const Text('Log Out', textAlign: TextAlign.center),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

const String _loadingValue = 'Loading…';
const String _failedValue = "Couldn't load";

final Uri problemReportUri = Uri(
  scheme: 'mailto',
  path: supportEmailUri.path,
  query: 'subject=${Uri.encodeComponent('Problem in the SaveSpoon app')}',
);

Future<void> _email(BuildContext context, Uri uri) async {
  final messenger = ScaffoldMessenger.of(context);
  if (!await ExternalLinks.opener(uri)) {
    messenger.showSnackBar(const SnackBar(content: Text(emailAppFailed)));
  }
}

class _HelpLink extends StatelessWidget {
  const _HelpLink({
    required this.id,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final String id;
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        key: ValueKey(id),
        // Rows close together, each still a comfortable tap.
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 44),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          alignment: AlignmentDirectional.centerStart,
          // No space before the icon, so it lines up with the section title.
          padding: const EdgeInsetsDirectional.only(end: AppSpacing.sm),
        ),
        onPressed: onPressed,
        icon: LargeText.buttonLead(context, Icon(icon)),
        // A list of links, so the words line up on the left when they wrap.
        label: Text(label, textAlign: TextAlign.start),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    super.key,
    required this.title,
    required this.children,
    this.onEdit,
    this.editLabel,
    this.tallContent = false,
  });

  final String title;
  final List<Widget> children;
  final VoidCallback? onEdit;
  final String? editLabel;
  // The content brings its own space above (rows of buttons), so the title
  // row keeps only its words' height and the gap matches other sections.
  final bool tallContent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: AppColors.page,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            // Without the 48-high row, the title keeps the same space above.
            padding: EdgeInsets.only(
              top: tallContent
                  ? math.max(
                      0.0,
                      (48 -
                              FirstLineIcon.lineHeight(
                                context,
                                Theme.of(context).textTheme.titleMedium,
                              )) /
                          2,
                    )
                  : 0,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: tallContent
                      ? Text(
                          title,
                          style: Theme.of(context).textTheme.titleMedium,
                        )
                      : SectionTitle(title),
                ),
                if (onEdit != null)
                  IconButton(
                    tooltip: editLabel,
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: onEdit,
                  )
                else if (!tallContent)
                  const SizedBox(height: 48),
              ],
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.animateValue = false,
    this.semanticsValue,
    this.muted = false,
  });

  final IconData icon;
  final String label;
  final String value;
  // Read out in place of [value], e.g. an email without its break points.
  final String? semanticsValue;
  // Only the value folds to its new text; the icon and label stay still.
  final bool animateValue;
  // A stand-in value, such as while loading.
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final labelStyle = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: AppColors.textMuted);
    return Padding(
      padding: const EdgeInsets.only(
        right: AppSpacing.sm,
        bottom: AppSpacing.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TwoLineIcon(icon, color: AppColors.textMuted, titleStyle: labelStyle),
          SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: labelStyle),
                if (animateValue)
                  FoldSwitcher(
                    child: Align(
                      key: ValueKey(value),
                      alignment: Alignment.centerLeft,
                      child: Text(value),
                    ),
                  )
                else
                  Text(
                    value,
                    semanticsLabel: semanticsValue,
                    style: muted ? labelStyle : null,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text, {this.isWarning = false});

  final String text;

  // Shown in red with a lock, for the password lock.
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    final warningStyle = TextStyle(color: error, fontWeight: FontWeight.w600);
    return Padding(
      padding: const EdgeInsets.only(
        right: AppSpacing.sm,
        bottom: AppSpacing.sm,
      ),
      child: isWarning
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FirstLineIcon(
                  Icons.lock_clock_outlined,
                  size: 18,
                  color: error,
                  style: warningStyle,
                ),
                SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
                Expanded(child: Text(text, style: warningStyle)),
              ],
            )
          : Text(text, style: const TextStyle(color: AppColors.textMuted)),
    );
  }
}

class _ChangeBanner extends StatelessWidget {
  const _ChangeBanner({required this.message, required this.onClose});

  final String message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      color: AppColors.primary,
      fontWeight: FontWeight.w600,
    );
    // The icon, the first line and the close button share one 48 dp line.
    final line = FirstLineIcon.lineHeight(context, style);
    final inset = line < 48 ? (48 - line) / 2 : 0.0;
    return Container(
      padding: const EdgeInsets.only(left: AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.primaryPale,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.primarySoft),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(
            height: 48,
            child: Icon(Icons.check_circle_outline, color: AppColors.primary),
          ),
          SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: inset),
              child: Text(message, style: style),
            ),
          ),
          IconButton(
            tooltip: 'Dismiss',
            icon: const Icon(Icons.close, color: AppColors.primary),
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}

// "Log out?" with Cancel and a red Log Out; logs out only on Log Out.
Future<void> confirmLogOut(
  BuildContext context,
  Future<void> Function() logOut,
) async {
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      titlePadding: dialogTitlePadding(context),
      contentPadding: dialogContentPadding(context),
      title: const DialogTitle('Log Out?'),
      content: const DialogBody(
        child: Text('You will need to log in again to use SaveSpoon.'),
      ),
      actions: dialogActions(
        context,
        secondary: TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel', textAlign: TextAlign.center),
        ),
        primary: FilledButton(
          key: const ValueKey('confirm-log-out'),
          style: AppButtonStyles.dangerFilled(context),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Log Out', textAlign: TextAlign.center),
        ),
      ),
    ),
  );
  if (sure == true) await logOut();
}
