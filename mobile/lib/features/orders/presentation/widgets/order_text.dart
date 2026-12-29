import 'package:flutter/material.dart';

import '../../../../core/widgets/info_box.dart';
import '../../../listings/presentation/widgets/listing_card.dart';

// "10:30 AM" never breaks before its AM or PM, "Dec 22" never splits, and
// a time range breaks after its dash, never before it.
String keepTimes(String text) => text
    .replaceAllMapped(
      RegExp(r'(\d) ([AaPp][Mm])\b'),
      (match) => '${match[1]}\u00a0${match[2]}',
    )
    .replaceAllMapped(
      RegExp(r'\b(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) (\d)'),
      (match) => '${match[1]}\u00a0${match[2]}',
    )
    .replaceAll(' - ', '\u00a0- ');

// A short last word ("up.", "out", "4242.") never sits alone on a line.
String keepLastWords(String text) {
  final at = text.lastIndexOf(' ');
  if (at <= 0 || text.length - at > 9) return text;
  return '${text.substring(0, at)}\u00a0${text.substring(at + 1)}';
}

// A name that ends in "…" past [maxLines], with [more] ("+ 2 more") always
// shown in full after it, so a long name never hides that there are more.
class NameWithMore extends StatelessWidget {
  const NameWithMore({
    super.key,
    required this.name,
    required this.maxLines,
    this.more = '',
    this.style,
    this.moreStyle,
    this.textAlign = TextAlign.start,
    this.textKey,
  });

  final String name;
  final String more;
  final int maxLines;
  final TextStyle? style;
  final TextStyle? moreStyle;
  final TextAlign textAlign;
  final Key? textKey;

  @override
  Widget build(BuildContext context) {
    if (more.isEmpty) {
      return Text(
        name,
        key: textKey,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        textAlign: textAlign,
        style: style,
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final base = DefaultTextStyle.of(context).style.merge(style);
        TextSpan span(String head) => TextSpan(
          text: head,
          children: [TextSpan(text: more, style: moreStyle)],
        );
        bool fits(String head) {
          final painter = TextPainter(
            text: TextSpan(style: base, children: [span(head)]),
            textScaler: MediaQuery.textScalerOf(context),
            textDirection: Directionality.of(context),
            textAlign: textAlign,
            maxLines: maxLines,
          )..layout(maxWidth: box.maxWidth);
          final fit = !painter.didExceedMaxLines;
          painter.dispose();
          return fit;
        }

        var head = name;
        if (box.maxWidth.isFinite && !fits(name)) {
          var low = 0;
          var high = name.length;
          while (low < high) {
            final mid = (low + high + 1) ~/ 2;
            if (fits('${name.substring(0, mid).trimRight()}…')) {
              low = mid;
            } else {
              high = mid - 1;
            }
          }
          head = '${name.substring(0, low).trimRight()}…';
        }
        return Text.rich(
          span(head),
          key: textKey,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          textAlign: textAlign,
          style: style,
          semanticsLabel: '$name$more',
        );
      },
    );
  }
}

// True while an order's pickup starts on a later day than [now].
bool pickupOnLaterDay(DateTime start, DateTime now) => DateTime(
  start.year,
  start.month,
  start.day,
).isAfter(DateTime(now.year, now.month, now.day));

// Near the top of an order picked up on a later day: "Pickup Tomorrow,
// 11:35 AM - 1:35 PM", so it never reads as today's.
class PickupDayNote extends StatelessWidget {
  const PickupDayNote({super.key, required this.start, required this.end});

  final DateTime start;
  final DateTime end;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InfoBox(
      key: const ValueKey('order-pickup-day'),
      tone: InfoTone.success,
      icon: Icons.event_outlined,
      child: Text(
        keepTimes('Pickup ${pickupRangeLabel(context, start, end)}'),
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
