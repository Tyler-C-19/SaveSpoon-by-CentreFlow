import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savespoon/core/widgets/loading_pulse.dart';

void main() {
  Future<double Function()> pump(
    WidgetTester tester, {
    bool still = false,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: still),
          child: const CustomScrollView(
            slivers: [
              SliverLoadingPulse(
                sliver: SliverToBoxAdapter(child: SizedBox(height: 100)),
              ),
            ],
          ),
        ),
      ),
    );
    return () => tester
        .widget<SliverFadeTransition>(find.byType(SliverFadeTransition))
        .opacity
        .value;
  }

  testWidgets('fades out and back while loading', (tester) async {
    final opacity = await pump(tester);
    expect(opacity(), 1);
    await tester.pump(const Duration(milliseconds: 890));
    expect(opacity(), lessThan(0.5));
    await tester.pump(const Duration(milliseconds: 900));
    expect(opacity(), greaterThan(0.9));
  });

  testWidgets('stays still when animations are off', (tester) async {
    final opacity = await pump(tester, still: true);
    await tester.pump(const Duration(milliseconds: 500));
    expect(opacity(), 1);
    expect(tester.hasRunningAnimations, isFalse);
  });
}
