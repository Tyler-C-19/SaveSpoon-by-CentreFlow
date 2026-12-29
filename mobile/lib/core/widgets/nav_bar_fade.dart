import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

// Hides what scrolls behind the tab bar, with a soft edge above it. [child]
// is the page's list, which should end [height] above the bar.
class NavBarFade extends StatelessWidget {
  const NavBarFade({super.key, required this.child});

  static const double height = 32;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final navBar = MediaQuery.paddingOf(context).bottom;
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        Positioned(
          key: const ValueKey('nav-bar-fade'),
          left: 0,
          right: 0,
          bottom: 0,
          height: navBar + height,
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
                  stops: [0, height / (navBar + height), 1],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
