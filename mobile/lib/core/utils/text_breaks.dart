// Where long words may break when wrapped.
import 'package:flutter/widgets.dart';

const String _wordBreak = '\u200B';
const String _noBreakSpace = '\u00A0';
final RegExp _email = RegExp(r'[^\s@]+@[^\s@]+\.[^\s@]*[^\s@.]');

// An email that wraps only after its "@" or a ".", never inside a part.
String breakableEmail(String email) => email
    .replaceAll('@', '@$_wordBreak')
    .replaceAllMapped(RegExp(r'\.(?=.)'), (_) => '.$_wordBreak');

// Every email in [text] made breakable as [breakableEmail] does.
String withBreakableEmails(String text) =>
    text.replaceAllMapped(_email, (match) => breakableEmail(match[0]!));

// Text whose emails move whole to the next line, and wrap (at the "@" or a
// ".") only when one is wider than a line of its own.
class EmailText extends StatelessWidget {
  const EmailText(this.text, {super.key, this.style, this.textAlign});

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Text(
      text.replaceAllMapped(_email, (match) {
        final painter = TextPainter(
          text: TextSpan(
            text: match[0],
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final fits = painter.width <= box.maxWidth;
        painter.dispose();
        return fits ? match[0]! : breakableEmail(match[0]!);
      }),
      style: style,
      textAlign: textAlign,
    ),
  );
}

// [text] kept on one line wherever its spaces are, such as a brand name.
String unbroken(String text) => text.replaceAll(' ', _noBreakSpace);
