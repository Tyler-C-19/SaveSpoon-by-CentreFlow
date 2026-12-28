import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../domain/smart_search.dart';
import 'icon_scale.dart';

// Says how a sentence was read: a line when the AI found filters in it, plus
// anything it couldn't filter. The word rules used when the AI can't answer
// add no line of their own. Nothing at all when there is nothing to say.
class UnderstoodNote extends StatelessWidget {
  const UnderstoodNote({
    super.key,
    required this.understanding,
    this.showLocation = true,
  });

  final SearchUnderstanding understanding;
  final bool showLocation;

  static List<String> linesFor(
    SearchUnderstanding understanding, {
    bool showLocation = true,
  }) => [
    if (understanding.cantFilter.isNotEmpty)
      "Can't filter out ${understanding.cantFilter.join(', ')} yet, so check "
          "each item's allergens.",
    if (showLocation && understanding.needsLocation)
      'Turn on location to sort by nearest.',
  ];

  // Tells a note apart from the last one, so a change folds in afresh.
  static String keyFor(
    SearchUnderstanding understanding, {
    bool showLocation = true,
  }) =>
      'note-${understanding.byAi}-'
      '${linesFor(understanding, showLocation: showLocation).join()}';

  static bool hasContent(
    SearchUnderstanding understanding, {
    bool showLocation = true,
  }) =>
      _aiLine(understanding) ||
      linesFor(understanding, showLocation: showLocation).isNotEmpty;

  static bool _aiLine(SearchUnderstanding understanding) =>
      understanding.byAi && understanding.readSomething;

  @override
  Widget build(BuildContext context) {
    final lines = linesFor(understanding, showLocation: showLocation);
    final ai = _aiLine(understanding);
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: AppColors.textMuted);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (ai)
            Row(
              children: [
                Icon(
                  Icons.auto_awesome,
                  size: 16 * iconScale(context),
                  color: AppColors.primary,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Understood by SaveSpoon AI',
                    key: const ValueKey('understood-label'),
                    style: style?.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          for (final (index, line) in lines.indexed)
            Padding(
              padding: EdgeInsets.only(
                top: index == 0 && !ai ? 0 : AppSpacing.xs,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline,
                    size: 16 * iconScale(context),
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(child: Text(line, style: style)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// Shown while the AI reads a sentence: a sparkle that turns and pulses.
// It stays still when the phone asks for reduced motion.
class AiReading extends StatefulWidget {
  const AiReading({super.key});

  static const String text = 'SaveSpoon AI is reading your search…';
  static const Duration cycle = Duration(milliseconds: 1400);
  // Shorter waits show nothing.
  static const Duration showAfter = Duration(milliseconds: 500);

  @override
  State<AiReading> createState() => _AiReadingState();
}

class _AiReadingState extends State<AiReading>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: AiReading.cycle,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _spin.stop();
    } else if (!_spin.isAnimating) {
      _spin.repeat();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: AppColors.primary, fontWeight: FontWeight.w600);
    final pulse = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.85, end: 1.15), weight: 1),
      TweenSequenceItem(tween: Tween(begin: 1.15, end: 0.85), weight: 1),
    ]).animate(CurvedAnimation(parent: _spin, curve: Curves.easeInOut));
    return Padding(
      key: const ValueKey('ai-reading'),
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Row(
        children: [
          RotationTransition(
            turns: _spin,
            child: ScaleTransition(
              scale: pulse,
              child: Icon(
                Icons.auto_awesome,
                size: 16 * iconScale(context),
                color: AppColors.primary,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(child: Text(AiReading.text, style: style)),
        ],
      ),
    );
  }
}
