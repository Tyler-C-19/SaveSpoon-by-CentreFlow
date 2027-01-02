import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../utils/external_links.dart';
import '../utils/large_text.dart';
import 'app_button.dart';
import 'info_box.dart';
import 'readable_width.dart';
import 'scaled_icons.dart';
import 'scroll_edge_fade.dart';

final Uri ownCopyUri = Uri.https(
  'github.com',
  '/Tyler-C-19/SaveSpoon-by-CentreFlow',
).replace(fragment: '-if-savespoon-is-no-longer-maintained');

// The whole app once the service has ended: nothing else starts.
class ServiceEndedApp extends StatelessWidget {
  const ServiceEndedApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SaveSpoon',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: ReadableWidth(child: ScaledIcons(child: child!)),
      ),
      home: const ServiceEndedPage(),
    );
  }
}

class ServiceEndedPage extends StatelessWidget {
  const ServiceEndedPage({super.key});

  Future<void> _openCode(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    if (await ExternalLinks.opener(ownCopyUri)) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text("Couldn't open your browser.")),
      );
  }

  // Large text needs the room, and so does somewhat larger text on a short
  // screen.
  static bool _showsLogo(BuildContext context) =>
      !LargeText.isLarge(context) &&
      !(LargeText.scaleOf(context) >= 1.3 &&
          MediaQuery.sizeOf(context).height < 700);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final large = LargeText.isLarge(context);
    return Scaffold(
      // Below the page, so a message never covers it.
      bottomNavigationBar: const SafeArea(
        child: Padding(
          padding: EdgeInsets.all(AppSpacing.md),
          child: AppButton(label: 'Close App', onPressed: SystemNavigator.pop),
        ),
      ),
      body: SafeArea(
        child: ScrollEdgeFade(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - AppSpacing.md * 2,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_showsLogo(context)) ...[
                      Image.asset(
                        'assets/images/mark.png',
                        height: 80,
                        excludeFromSemantics: true,
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    Semantics(
                      header: true,
                      child: Text(
                        'SaveSpoon Has Ended',
                        textAlign: TextAlign.center,
                        style: text.headlineMedium,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'SaveSpoon was a student project at UTM. '
                      "It's no longer maintained, so this app has stopped "
                      'connecting.',
                      textAlign: TextAlign.center,
                      style: text.bodyLarge,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    InfoBox(
                      tone: InfoTone.warning,
                      textStyle: text.bodyLarge,
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Please uninstall this app.',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          SizedBox(height: AppSpacing.xs),
                          Text(
                            "Don't trust websites or emails that use "
                            'savespoon.com. The address may now belong '
                            'to someone else.',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'Thank you for helping save good food.',
                      textAlign: TextAlign.center,
                      style: text.bodyMedium?.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      'Want to run your own copy?',
                      textAlign: TextAlign.center,
                      style: text.bodyMedium,
                    ),
                    if (large) const SizedBox(height: AppSpacing.sm),
                    Center(
                      child: TextButton.icon(
                        onPressed: () => _openCode(context),
                        icon: LargeText.buttonLead(
                          context,
                          const Icon(Icons.open_in_new),
                        ),
                        label: const Text(
                          'View the Code on GitHub',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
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
