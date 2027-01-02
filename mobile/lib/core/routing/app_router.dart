import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../features/onboarding/presentation/intro_gate.dart';
import '../../features/auth/data/auth_repository.dart';
import '../../features/auth/presentation/pages/account_suspended_page.dart';
import '../../features/auth/presentation/pages/complete_google_page.dart';
import '../../features/auth/presentation/pages/forgot_password_page.dart';
import '../../features/auth/presentation/pages/login_page.dart';
import '../../features/auth/presentation/pages/register_page.dart';
import '../../features/auth/presentation/pages/reset_password_page.dart';
import '../../features/auth/presentation/pages/splash_page.dart';
import '../../features/auth/presentation/pages/verify_email_page.dart';
import '../../features/auth/presentation/providers/auth_provider.dart';
import '../../features/cart/presentation/pages/cart_page.dart';
import '../../features/cart/presentation/providers/cart_provider.dart';
import '../../features/home/presentation/pages/home_page.dart';
import '../../features/home/presentation/widgets/role_shell.dart';
import '../../features/listings/domain/listing.dart';
import '../../features/listings/presentation/pages/add_listing_page.dart';
import '../../features/listings/presentation/pages/food_details_page.dart';
import '../../features/listings/presentation/pages/relist_page.dart';
import '../../features/listings/presentation/pages/search_page.dart';
import '../../features/listings/presentation/pages/vendor_listing_page.dart';
import '../../features/listings/presentation/pages/vendor_listings_page.dart';
import '../../features/listings/presentation/providers/listing_changes.dart';
import '../../features/notifications/presentation/pages/notification_settings_page.dart';
import '../../features/payments/presentation/pages/payment_settings_page.dart';
import '../../features/notifications/presentation/pages/notifications_page.dart';
import '../../features/orders/domain/order.dart';
import '../../features/orders/presentation/pages/order_confirmation_page.dart';
import '../../features/orders/presentation/pages/order_route_page.dart';
import '../../features/orders/presentation/pages/orders_page.dart';
import '../../features/orders/presentation/widgets/pickup_link_opener.dart';
import '../../features/profile/domain/food_prefs.dart';
import '../../features/profile/domain/user_profile.dart';
import '../../features/profile/presentation/pages/change_password_page.dart';
import '../../features/profile/presentation/pages/edit_details_page.dart';
import '../../features/profile/presentation/pages/food_prefs_page.dart';
import '../../features/profile/presentation/pages/profile_page.dart';
import '../../features/profile/presentation/widgets/location_change_dialog.dart';
import '../../features/seller_profile/domain/vendor_profile.dart';
import '../../features/seller_profile/presentation/pages/vendor_setup_page.dart';
import '../../features/vendor_orders/presentation/pages/vendor_order_details_page.dart';
import '../../features/vendor_orders/presentation/pages/vendor_orders_page.dart';
import '../theme/app_theme.dart';
import '../../features/seller_profile/presentation/pages/stall_page.dart';
import '../../features/seller_profile/presentation/pages/stall_photos_page.dart';
import '../widgets/page_messages.dart';
import '../widgets/readable_width.dart';

abstract final class AppRoutes {
  static const String splash = '/';
  static const String login = '/login';
  static const String accountSuspended = '/account-suspended';
  static const String register = '/register';
  static const String verifyEmail = '/verify-email';
  static const String forgotPassword = '/forgot-password';
  static const String resetPassword = '/reset-password';
  static const String completeGoogle = '/complete-google';
  static const String customerHome = '/customer/home';
  static const String customerSearch = '/customer/search';
  static const String customerCart = '/customer/cart';
  static const String customerOrders = '/customer/orders';
  static const String foodDetails = '/customer/food/:id';
  static const String orderConfirmation = '/customer/order-placed';
  static const String orderDetails = '/customer/orders/:id';
  static const String customerProfile = '/customer/profile';
  static const String vendorSetup = '/vendor/setup';
  static const String vendorHome = '/vendor/home';
  static const String vendorListings = '/vendor/listings';
  static const String vendorAddListing = '/vendor/listings/new';
  static const String vendorListing = '/vendor/listings/:id';
  static const String vendorRelist = '/vendor/listings/:id/relist';
  static const String vendorEditListing = '/vendor/listings/:id/edit';
  static const String vendorOrders = '/vendor/orders';
  static const String vendorOrder = '/vendor/orders/:id';
  static const String vendorProfile = '/vendor/profile';
  static const String vendorBusinessEdit = '/vendor/profile/business';
  static const String vendorStallPhotos = '/vendor/profile/stall-photos';
  static const String stall = '/customer/stall/:id';

  static String notificationsFor(String role) => '/$role/notifications';

  static String profileNotificationsFor(String role) =>
      '/$role/profile/notifications';

  // My Profile > Payment, customers only.
  static const String customerProfilePayment = '/customer/profile/payment';
  static const String customerProfileFoodPrefs =
      '/customer/profile/food-preferences';

  static String profileEditFor(String role) => '/$role/profile/edit';
  static String profilePasswordFor(String role) => '/$role/profile/password';

  static String orderDetailsFor(String id) => '/customer/orders/$id';

  static String foodDetailsFor(String id) => '/customer/food/$id';

  // The stall page of the stall selling listing [id].
  static String stallFor(String id) => '/customer/stall/$id';

  static String vendorListingFor(String id) => '/vendor/listings/$id';

  static String vendorRelistFor(String id) => '/vendor/listings/$id/relist';

  static String vendorEditListingFor(String id) => '/vendor/listings/$id/edit';

  static String vendorOrderFor(String id) => '/vendor/orders/$id';

  // The Orders tab showing one listing's orders.
  static String vendorOrdersFor(String listingId, {String? name}) => Uri(
    path: vendorOrders,
    queryParameters: {'listing': listingId, 'name': ?name},
  ).toString();

  static String homeFor(String? role) =>
      role == 'vendor' ? vendorHome : customerHome;
}

String? resolveRedirect({
  required String location,
  required bool signedIn,
  String? role,
  bool needsVendorSetup = false,
  bool suspendedNotice = false,
}) {
  if (location == AppRoutes.splash) return null;

  if (!signedIn && suspendedNotice) {
    return location == AppRoutes.accountSuspended
        ? null
        : AppRoutes.accountSuspended;
  }
  if (!signedIn && location == AppRoutes.accountSuspended) {
    return AppRoutes.login;
  }
  if (!signedIn) {
    final inApp =
        location.startsWith('/customer/') || location.startsWith('/vendor/');
    return inApp ? AppRoutes.login : null;
  }
  if (needsVendorSetup) {
    return location == AppRoutes.vendorSetup ? null : AppRoutes.vendorSetup;
  }
  if (location == AppRoutes.vendorSetup) return AppRoutes.homeFor(role);
  return location.startsWith('/$role/') ? null : AppRoutes.homeFor(role);
}

StatefulShellBranch _tab(String path, Widget page) => StatefulShellBranch(
  routes: [GoRoute(path: path, builder: (context, state) => page)],
);

Page<void> _fadeInPage(GoRouterState state, Widget child) =>
    CustomTransitionPage<void>(
      key: state.pageKey,
      transitionDuration: const Duration(milliseconds: 300),
      transitionsBuilder: (context, animation, secondary, child) => ColoredBox(
        color: AppColors.page,
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: child,
    );

// After the splash, Home fades in over the splash itself, which stays
// underneath until it has, so no blank frame shows between them.
Page<void> _shellPage(
  BuildContext context,
  GoRouterState state,
  Widget child,
) => _ShellPage(
  key: state.pageKey,
  afterSplash: state.extra == AppRoutes.splash,
  animated: !MediaQuery.disableAnimationsOf(context),
  child: child,
);

class _ShellPage extends Page<void> {
  const _ShellPage({
    required super.key,
    required this.afterSplash,
    required this.animated,
    required this.child,
  });

  final bool afterSplash;
  final bool animated;
  final Widget child;

  @override
  Route<void> createRoute(BuildContext context) => _ShellRoute(this);
}

class _ShellRoute extends PageRoute<void> {
  _ShellRoute(_ShellPage page)
    : _afterSplash = page.afterSplash,
      transitionDuration = !page.afterSplash
          ? const Duration(milliseconds: 300)
          : page.animated
          ? const Duration(milliseconds: 450)
          : Duration.zero,
      super(settings: page);

  final bool _afterSplash;

  @override
  final Duration transitionDuration;

  @override
  bool get maintainState => true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  AnimationController createAnimationController() => _afterSplash
      ? AnimationController(
          duration: transitionDuration,
          vsync: const _SteadyTickers(),
        )
      : super.createAnimationController();

  // The settings always hold the newest page.
  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => (settings as _ShellPage).child;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _afterSplash
      ? FadeTransition(
          opacity: animation.drive(CurveTween(curve: Curves.easeInOut)),
          child: child,
        )
      : ColoredBox(
          color: AppColors.page,
          child: FadeTransition(opacity: animation, child: child),
        );
}

// Moves on by two frames at most each time, so the slow frame that builds Home
// delays the fade rather than skipping it.
class _SteadyTickers implements TickerProvider {
  const _SteadyTickers();

  static const Duration _longestStep = Duration(milliseconds: 32);

  @override
  Ticker createTicker(TickerCallback onTick) {
    var last = Duration.zero;
    var shown = Duration.zero;
    return Ticker((elapsed) {
      final step = elapsed - last;
      last = elapsed;
      shown += step > _longestStep ? _longestStep : step;
      onTick(shown);
    });
  }
}

Page<T> _slideInPage<T>(GoRouterState state, Widget child) =>
    CustomTransitionPage<T>(
      key: state.pageKey,
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 250),
      transitionsBuilder: (context, animation, secondary, child) =>
          SlideTransition(
            position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero)
                .animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                    reverseCurve: Curves.easeInCubic,
                  ),
                ),
            child: child,
          ),
      child: child,
    );

void _openConfirmation(BuildContext context, List<Order> orders) {
  context.read<ListingChanges>().markChanged();
  context.push<void>(AppRoutes.orderConfirmation, extra: orders);
}

void _replaceWithConfirmation(BuildContext context, List<Order> orders) {
  context.read<ListingChanges>().markChanged();
  context.pushReplacement(AppRoutes.orderConfirmation, extra: orders);
}

Future<Listing?> _openListing(BuildContext context, Listing listing) async {
  await context.push<void>(
    AppRoutes.vendorListingFor(listing.id),
    extra: listing,
  );
  return null;
}

Future<Listing?> _relist(BuildContext context, Listing listing) => context
    .push<Listing>(AppRoutes.vendorRelistFor(listing.id), extra: listing);

Future<Listing?> _editListing(BuildContext context, Listing listing) => context
    .push<Listing>(AppRoutes.vendorEditListingFor(listing.id), extra: listing);

Future<String> _addToCart(BuildContext context, String id, int quantity) =>
    context.read<CartProvider>().addItem(id, quantity);

GoRouter createAppRouter(AuthProvider auth) => GoRouter(
  initialLocation: AppRoutes.splash,
  // A pickup QR link the app was started from waits in PickupLinks.
  overridePlatformDefaultLocation: true,
  // "Added to cart" and the like go when a page opens or closes.
  observers: [PageMessageCloser(), ScrimObserver()],
  refreshListenable: auth,
  redirect: (context, state) => resolveRedirect(
    location: state.matchedLocation,
    signedIn: auth.status == AuthStatus.authenticated,
    role: auth.user?.role,
    needsVendorSetup: auth.user?.needsVendorSetup ?? false,
    suspendedNotice: auth.showSuspendedNotice,
  ),
  routes: [
    GoRoute(
      path: AppRoutes.splash,
      builder: (context, state) => const SplashPage(),
    ),
    GoRoute(
      path: AppRoutes.login,
      pageBuilder: (context, state) => state.extra == AppRoutes.splash
          ? CustomTransitionPage(
              key: state.pageKey,
              transitionDuration: Duration.zero,
              transitionsBuilder: (context, animation, secondary, child) =>
                  child,
              child: const PickupLinkOpener(
                child: LoginPage(sheetRises: false),
              ),
            )
          : _fadeInPage(state, const PickupLinkOpener(child: LoginPage())),
    ),
    GoRoute(
      path: AppRoutes.accountSuspended,
      pageBuilder: (context, state) => _fadeInPage(
        state,
        AccountSuspendedPage(
          message: auth.signedOutMessage ?? '',
          onDone: () {
            auth.dismissSuspendedNotice();
            context.go(AppRoutes.login);
          },
        ),
      ),
    ),
    GoRoute(
      path: AppRoutes.register,
      pageBuilder: (context, state) => _slideInPage(
        state,
        RegisterPage(initialEmail: state.extra as String?),
      ),
    ),
    GoRoute(
      path: AppRoutes.verifyEmail,
      pageBuilder: (context, state) =>
          _slideInPage(state, VerifyEmailPage(email: state.extra as String)),
    ),
    GoRoute(
      path: AppRoutes.completeGoogle,
      pageBuilder: (context, state) => _slideInPage(
        state,
        CompleteGooglePage(profile: state.extra as GoogleProfile),
      ),
    ),
    GoRoute(
      path: AppRoutes.forgotPassword,
      pageBuilder: (context, state) =>
          _slideInPage(state, const ForgotPasswordPage()),
    ),
    GoRoute(
      path: AppRoutes.resetPassword,
      pageBuilder: (context, state) =>
          _slideInPage(state, ResetPasswordPage(email: state.extra as String)),
    ),
    GoRoute(
      path: AppRoutes.vendorSetup,
      pageBuilder: (context, state) =>
          _fadeInPage(state, const VendorSetupPage()),
    ),
    GoRoute(
      path: AppRoutes.vendorAddListing,
      pageBuilder: (context, state) => _slideInPage<Listing>(
        state,
        AddListingPage(
          existing: state.extra as List<Listing>? ?? const [],
          onOpenExisting: _openListing,
          onRelistExisting: _relist,
        ),
      ),
    ),
    GoRoute(
      path: AppRoutes.vendorRelist,
      pageBuilder: (context, state) => _slideInPage<Listing>(
        state,
        RelistPage(listing: state.extra as Listing),
      ),
    ),
    GoRoute(
      path: AppRoutes.vendorEditListing,
      pageBuilder: (context, state) => _slideInPage<Listing>(
        state,
        AddListingPage(
          editing: state.extra as Listing,
          onViewOrders: (context) => context.go(
            AppRoutes.vendorOrdersFor(
              state.pathParameters['id']!,
              name: (state.extra as Listing).title,
            ),
          ),
          onOpenExisting: _openListing,
          onRelistExisting: _relist,
        ),
      ),
    ),
    GoRoute(
      path: AppRoutes.vendorListing,
      pageBuilder: (context, state) => _slideInPage<void>(
        state,
        VendorListingPage(
          listingId: state.pathParameters['id']!,
          initial: state.extra as Listing?,
          onRelist: _relist,
          onEdit: _editListing,
          onViewOrders: (context) => context.go(
            AppRoutes.vendorOrdersFor(
              state.pathParameters['id']!,
              name: (state.extra as Listing?)?.title,
            ),
          ),
        ),
      ),
    ),
    for (final role in ['customer', 'vendor']) ...[
      GoRoute(
        path: AppRoutes.profileEditFor(role),
        pageBuilder: (context, state) =>
            _slideInPage<ProfileChange>(state, const EditDetailsPage()),
      ),
      GoRoute(
        path: AppRoutes.profilePasswordFor(role),
        pageBuilder: (context, state) =>
            _slideInPage<String>(state, const ChangePasswordPage()),
      ),
    ],
    for (final role in ['customer', 'vendor']) ...[
      // Opened from the header, like Notifications, on top of the tabs.
      GoRoute(
        path: role == 'vendor'
            ? AppRoutes.vendorProfile
            : AppRoutes.customerProfile,
        pageBuilder: (context, state) =>
            _slideInPage<void>(state, const ProfilePage()),
      ),
      GoRoute(
        path: AppRoutes.notificationsFor(role),
        pageBuilder: (context, state) =>
            _slideInPage<void>(state, NotificationsPage(role: role)),
      ),
      GoRoute(
        path: AppRoutes.profileNotificationsFor(role),
        pageBuilder: (context, state) =>
            _slideInPage<String>(state, NotificationSettingsPage(role: role)),
      ),
    ],
    GoRoute(
      path: AppRoutes.customerProfilePayment,
      pageBuilder: (context, state) =>
          _slideInPage<void>(state, const PaymentSettingsPage()),
    ),
    GoRoute(
      path: AppRoutes.customerProfileFoodPrefs,
      pageBuilder: (context, state) => _slideInPage<String>(
        state,
        FoodPrefsPage(current: state.extra as FoodPrefs?),
      ),
    ),
    GoRoute(
      path: AppRoutes.vendorBusinessEdit,
      pageBuilder: (context, state) => _slideInPage<String>(
        state,
        VendorSetupPage(
          initial: state.extra as VendorProfile,
          confirmLocationChange: confirmLocationChange,
        ),
      ),
    ),
    GoRoute(
      path: AppRoutes.vendorStallPhotos,
      pageBuilder: (context, state) =>
          _slideInPage<String>(state, const StallPhotosPage()),
    ),
    GoRoute(
      path: AppRoutes.stall,
      pageBuilder: (context, state) => _slideInPage<void>(
        state,
        StallPage(
          listingId: state.pathParameters['id']!,
          listing: state.extra as Listing?,
        ),
      ),
    ),
    GoRoute(
      path: AppRoutes.foodDetails,
      pageBuilder: (context, state) => _slideInPage<String>(
        state,
        FoodDetailsPage(
          listingId: state.pathParameters['id']!,
          onAddToCart: _addToCart,
          onOrdered: _replaceWithConfirmation,
        ),
      ),
    ),
    GoRoute(
      path: AppRoutes.orderConfirmation,
      pageBuilder: (context, state) => _slideInPage<void>(
        state,
        OrderConfirmationPage(
          orders: state.extra as List<Order>,
          onDone: (context) => context.go(AppRoutes.customerHome),
        ),
      ),
    ),
    GoRoute(
      path: AppRoutes.vendorOrder,
      pageBuilder: (context, state) => _slideInPage<void>(
        state,
        VendorOrderDetailsPage(orderId: state.pathParameters['id']!),
      ),
    ),
    GoRoute(
      path: AppRoutes.orderDetails,
      pageBuilder: (context, state) => _slideInPage<void>(
        state,
        OrderRoutePage(
          orderId: state.pathParameters['id']!,
          initial: state.extra,
        ),
      ),
    ),
    StatefulShellRoute.indexedStack(
      pageBuilder: (context, state, shell) => _shellPage(
        context,
        state,
        IntroGate(
          role: 'customer',
          child: RoleShell(shell: shell, tabs: RoleShell.customerTabs),
        ),
      ),
      branches: [
        _tab(AppRoutes.customerHome, const HomePage(showBrowse: true)),
        _tab(AppRoutes.customerSearch, const SearchPage()),
        _tab(
          AppRoutes.customerCart,
          const CartPage(onOrdered: _openConfirmation),
        ),
        _tab(AppRoutes.customerOrders, const OrdersPage()),
      ],
    ),
    StatefulShellRoute.indexedStack(
      pageBuilder: (context, state, shell) => _shellPage(
        context,
        state,
        IntroGate(
          role: 'vendor',
          child: RoleShell(shell: shell, tabs: RoleShell.vendorTabs),
        ),
      ),
      branches: [
        _tab(AppRoutes.vendorHome, const HomePage()),
        _tab(AppRoutes.vendorListings, const VendorListingsPage()),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: AppRoutes.vendorOrders,
              builder: (context, state) {
                final query = state.uri.queryParameters;
                final listing = query['listing'];
                return VendorOrdersPage(
                  key: ValueKey('vendor-orders-$listing'),
                  listingId: listing,
                  listingName: query['name'],
                  onOpenOrder: (context, id) =>
                      context.push<void>(AppRoutes.vendorOrderFor(id)),
                  onClearFilter: (context) =>
                      context.go(AppRoutes.vendorOrders),
                  onPickItem: (context, id, name) =>
                      context.go(AppRoutes.vendorOrdersFor(id, name: name)),
                );
              },
            ),
          ],
        ),
      ],
    ),
  ],
);
