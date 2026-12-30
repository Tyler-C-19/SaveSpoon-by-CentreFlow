import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/routing/app_router.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../cart/presentation/providers/cart_provider.dart';
import '../../../cart/presentation/widgets/cart_tab_icon.dart';
import '../../../listings/presentation/widgets/icon_scale.dart';
import '../../../listings/presentation/widgets/listing_image.dart';
import '../../../notifications/presentation/widgets/notification_bell.dart';
import '../../../notifications/presentation/widgets/notification_link_opener.dart';
import '../../../onboarding/presentation/nav_tour.dart';
import '../../../orders/presentation/widgets/pickup_link_opener.dart';
import '../../../sales/domain/sales_summary.dart' show firstNameOf;
import '../../../../core/widgets/page_messages.dart';

class RoleTab {
  const RoleTab(this.label, this.icon, {this.isCart = false});

  final String label;
  final IconData icon;
  final bool isCart;
}

class RoleShell extends StatelessWidget {
  const RoleShell({super.key, required this.shell, required this.tabs});

  // My Profile opens on top from the header, like Notifications.
  static const List<RoleTab> customerTabs = [
    RoleTab('Home', Icons.home_outlined),
    RoleTab('Search', Icons.search),
    RoleTab('Cart', Icons.shopping_cart_outlined, isCart: true),
    RoleTab('Orders', Icons.receipt_long_outlined),
  ];

  static const List<RoleTab> vendorTabs = [
    RoleTab('Home', Icons.home_outlined),
    RoleTab('Listings', Icons.fastfood_outlined),
    RoleTab('Orders', Icons.receipt_long_outlined),
  ];

  static const profileKey = ValueKey('header-profile');

  final StatefulNavigationShell shell;
  final List<RoleTab> tabs;

  String get role => identical(tabs, vendorTabs) ? 'vendor' : 'customer';

  void _go(BuildContext context, int index) {
    // A page's message stays with its page.
    PageMessages.close();
    if (tabs[index].isCart) context.read<CartProvider>().refresh();
    shell.goBranch(index, initialLocation: index == shell.currentIndex);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final user = context.watch<AuthProvider?>()?.user;
    final name = user?.name ?? '';
    final iconSize = 24 * iconScale(context).clamp(1.0, 1.6);
    final barHeight = 64 + (iconSize - 24) * 1.5;
    return Scaffold(
      extendBody: true,
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        centerTitle: false,
        titleSpacing: AppSpacing.md,
        title: const _Brand(),
        actions: [
          Row(
            key: TourKeys.header,
            mainAxisSize: MainAxisSize.min,
            children: [
              NotificationBell(role: role),
              ProfileChip(
                key: profileKey,
                name: name,
                photoUrl: user?.photoUrl,
                selected: false,
                onTap: () {
                  PageMessages.close();
                  context.push(
                    role == 'vendor'
                        ? AppRoutes.vendorProfile
                        : AppRoutes.customerProfile,
                  );
                },
              ),
            ],
          ),
          const SizedBox(width: AppSpacing.md),
        ],
      ),
      body: ScrollEdgeFade(
        end: false,
        child: NotificationLinkOpener(
          role: role,
          child: PickupLinkOpener(role: role, child: shell),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            0,
            AppSpacing.md,
            AppSpacing.md,
          ),
          // The bar's colour is painted on its rounded shape rather than
          // clipped to it, so the cart count can reach past its edge.
          child: Material(
            key: TourKeys.bar,
            color: colorScheme.surfaceContainer,
            elevation: 6,
            shape: StadiumBorder(
              side: BorderSide(color: colorScheme.outlineVariant),
            ),
            child: NavigationBarTheme(
              data: NavigationBarThemeData(
                iconTheme: WidgetStateProperty.resolveWith(
                  (states) => IconThemeData(
                    size: iconSize,
                    color: states.contains(WidgetState.selected)
                        ? colorScheme.onSecondaryContainer
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
                labelTextStyle: WidgetStateProperty.resolveWith(
                  (states) => Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: states.contains(WidgetState.selected)
                        ? colorScheme.onSurface
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              child: NavigationBar(
                height: barHeight,
                backgroundColor: Colors.transparent,
                elevation: 0,
                labelBehavior: iconScale(context) > 1.4
                    ? NavigationDestinationLabelBehavior.onlyShowSelected
                    : NavigationDestinationLabelBehavior.alwaysShow,
                selectedIndex: shell.currentIndex,
                onDestinationSelected: (index) => _go(context, index),
                destinations: [
                  for (final tab in tabs)
                    NavigationDestination(
                      icon: tab.isCart
                          ? CartTabIcon(icon: tab.icon)
                          : Icon(tab.icon),
                      label: tab.label,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// The spoon mark with the name beside it; the mark alone whenever the whole
// name would not fit beside the widest bell and Profile chip, so the name
// doesn't come and go with the count or the first name. The chip drops its
// first name before the name here is hidden.
class _Brand extends StatelessWidget {
  const _Brand();

  static double _mark(BuildContext context) =>
      28 * iconScale(context).clamp(1.0, 1.4);

  static TextStyle? _style(BuildContext context) {
    final theme = Theme.of(context);
    return theme.textTheme.titleLarge?.copyWith(
      color: theme.colorScheme.primary,
      fontWeight: FontWeight.w700,
    );
  }

  // The mark, the gap and the whole name.
  static double fullWidth(BuildContext context) {
    final word = TextPainter(
      text: TextSpan(text: 'SaveSpoon', style: _style(context)),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = _mark(context) + AppSpacing.sm + word.width;
    word.dispose();
    return width;
  }

  // The header's room for this beside the bell and a chip [chip] wide.
  static double roomBeside(BuildContext context, double chip) =>
      MediaQuery.sizeOf(context).width -
      AppSpacing.md * 2 -
      NavigationToolbar.kMiddleSpacing -
      NotificationBell.widthFor(context) -
      chip;

  @override
  Widget build(BuildContext context) {
    final mark = _mark(context);
    final style = _style(context);
    return Semantics(
      label: 'SaveSpoon',
      header: true,
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final needed = fullWidth(context);
          final fits =
              needed <= roomBeside(context, ProfileChip.widestFor(context)) &&
              needed <= constraints.maxWidth;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset('assets/images/mark.png', width: mark, height: mark),
              if (fits) ...[
                const SizedBox(width: AppSpacing.sm),
                Text('SaveSpoon', maxLines: 1, softWrap: false, style: style),
              ],
            ],
          );
        },
      ),
    );
  }
}

String initialsOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  final letters = parts.take(2).map((p) => p[0].toUpperCase()).join();
  return letters.isEmpty ? '?' : letters;
}

// Profile, next to the bell: the picture (or initials) and first name, or the
// circle alone when text is large or the screen narrow.
class ProfileChip extends StatelessWidget {
  const ProfileChip({
    super.key,
    required this.name,
    this.photoUrl,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final String? photoUrl;
  final bool selected;
  final VoidCallback onTap;

  // The first name shows only while the whole "SaveSpoon" still fits beside
  // the chip at its widest.
  static bool _roomy(BuildContext context) =>
      iconScale(context) < 1.3 &&
      MediaQuery.sizeOf(context).width >= 380 &&
      _Brand.fullWidth(context) <=
          _Brand.roomBeside(context, _namedWidth(context));

  static double _circle(BuildContext context) =>
      32 * iconScale(context).clamp(1.0, 1.3);

  static double _namedWidth(BuildContext context) {
    final circle = _circle(context);
    return (48 - circle) / 2 + circle + AppSpacing.sm + 96 + AppSpacing.md;
  }

  // The chip's width with the longest first name it shows.
  static double widestFor(BuildContext context) =>
      _roomy(context) ? _namedWidth(context) : 48;

  // The initials show until the picture is ready, or when there is none. My
  // Profile shows the same picture, so it is already loaded there. The green
  // circle behind shows as a ring around the picture.
  Widget _picture(double circle, Widget initials) {
    final url = photoUrl;
    if (url == null) return initials;
    final size = circle - 4 * circle / 32;
    return ClipOval(
      child: Image(
        image: listingPhotoProvider(url),
        width: size,
        height: size,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        frameBuilder: (_, child, frame, _) =>
            frame == null ? Center(child: initials) : child,
        errorBuilder: (_, _, _) => Center(child: initials),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final roomy = _roomy(context);
    final first = firstNameOf(name);
    final circle = _circle(context);
    return Semantics(
      button: true,
      selected: selected,
      label: 'Profile, $name',
      excludeSemantics: true,
      child: Tooltip(
        message: 'Profile',
        child: Material(
          color: selected
              ? colors.secondaryContainer
              : colors.surfaceContainerHigh,
          shape: const StadiumBorder(),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  (48 - circle) / 2,
                  4,
                  roomy ? AppSpacing.md : (48 - circle) / 2,
                  4,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: circle,
                      height: circle,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: colors.primary,
                        shape: BoxShape.circle,
                      ),
                      child: _picture(
                        circle,
                        Text(
                          initialsOf(name),
                          textScaler: TextScaler.noScaling,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colors.onPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 13 * circle / 32,
                          ),
                        ),
                      ),
                    ),
                    if (roomy && first.isNotEmpty) ...[
                      const SizedBox(width: AppSpacing.sm),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 96),
                        child: Text(
                          first,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge,
                        ),
                      ),
                    ],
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
