import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/constants/service_end.dart';
import '../../../../core/utils/external_links.dart';
import '../../../../core/widgets/first_line_icon.dart';

final Uri termsUri = Uri.https('www.savespoon.com', '/terms/');
final Uri privacyUri = Uri.https('www.savespoon.com', '/privacy/');
const String websiteFailed = "Couldn't open the website.";
const String termsAgreementLabel = 'I agree to the Terms and Privacy Policy';

// The pages open in a browser tab over the app, so closing it returns straight to
// sign-up. Tests swap this so no browser opens.
LinkOpener openWebPage = launchWebPage;

// Never opens savespoon.com once the address has expired.
Future<bool> launchWebPage(Uri uri, {DateTime? now}) async {
  if (ServiceEnd.reached(baseUrl: '$uri', now: now)) return false;
  try {
    return await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
  } catch (_) {
    return false;
  }
}

const double _minTarget = 48;
const double _sideSlack = 8;
// Room above and below the sentence so a one-line link's target can reach 48 high.
const double _textInset = 14;

const String _lead = 'I agree to the ';
const String _terms = 'Terms';
const String _join = ' and ';
const String _privacy = 'Privacy Policy';

class _LinkArea {
  const _LinkArea(this.label, this.uri, this.rect);

  final String label;
  final Uri uri;
  final Rect rect;

  @override
  bool operator ==(Object other) =>
      other is _LinkArea && other.label == label && other.rect == rect;

  @override
  int get hashCode => Object.hash(label, rect);
}

// Only the checkbox ticks. "Terms" and "Privacy Policy" read as ordinary underlined
// words, with larger invisible tap areas laid over them; the plain words do nothing.
class TermsAgreementTick extends StatefulWidget {
  const TermsAgreementTick({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  State<TermsAgreementTick> createState() => _TermsAgreementTickState();
}

class _TermsAgreementTickState extends State<TermsAgreementTick> {
  final _sentence = GlobalKey();
  List<_LinkArea> _areas = const [];
  String? _pressed;

  Future<void> _open(Uri uri) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final opened = await openWebPage(uri);
    if (!opened) {
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text(websiteFailed)));
    }
  }

  // Places a tap area over every line piece of each linked word, once the sentence
  // has been laid out (it may wrap differently with larger text).
  void _measure(Duration _) {
    if (!mounted) return;
    final paragraph = _sentence.currentContext?.findRenderObject();
    if (paragraph is! RenderParagraph || !paragraph.hasSize) return;
    const termsStart = _lead.length;
    const privacyStart = termsStart + _terms.length + _join.length;
    final areas = [
      ..._piecesOf(paragraph, termsStart, _terms, termsUri),
      ..._piecesOf(paragraph, privacyStart, _privacy, privacyUri),
    ];
    if (!listEquals(areas, _areas)) setState(() => _areas = areas);
  }

  Iterable<_LinkArea> _piecesOf(
    RenderParagraph paragraph,
    int start,
    String label,
    Uri uri,
  ) {
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: start + label.length),
    );
    return boxes.map((box) {
      final word = box.toRect().shift(const Offset(0, _textInset));
      final width = word.width + _sideSlack * 2;
      final height = word.height < _minTarget ? _minTarget : word.height;
      return _LinkArea(
        label,
        uri,
        Rect.fromCenter(
          center: word.center,
          width: width < _minTarget ? _minTarget : width,
          height: height,
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback(_measure);
    TextStyle linkStyle(String label) {
      // A pressed link lightens, like the app's other plain-word links.
      final color = Theme.of(context).colorScheme.primary
          .withValues(alpha: _pressed == label ? 0.55 : 1);
      return TextStyle(
        color: color,
        fontWeight: FontWeight.w600,
        decoration: TextDecoration.underline,
        decorationColor: color,
      );
    }

    // The box sits level with the first line when the sentence wraps.
    final firstLine = _textInset + FirstLineIcon.lineHeight(context, null) / 2;
    final checkboxDrop = firstLine > 24 ? firstLine - 24 : 0.0;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(top: checkboxDrop),
          child: Checkbox(
            value: widget.value,
            onChanged: (ticked) => widget.onChanged(ticked ?? false),
            materialTapTargetSize: MaterialTapTargetSize.padded,
            visualDensity: VisualDensity.standard,
            semanticLabel: termsAgreementLabel,
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: _textInset),
                child: ExcludeSemantics(
                  child: Text.rich(
                    key: _sentence,
                    TextSpan(
                      text: _lead,
                      children: [
                        TextSpan(text: _terms, style: linkStyle(_terms)),
                        const TextSpan(text: _join),
                        TextSpan(text: _privacy, style: linkStyle(_privacy)),
                      ],
                    ),
                  ),
                ),
              ),
              for (final area in _areas)
                Positioned.fromRect(
                  rect: area.rect,
                  child: Semantics(
                    link: true,
                    label: area.label,
                    child: InkWell(
                      key: ValueKey('${area.label} ${area.rect}'),
                      onTap: () => _open(area.uri),
                      onHighlightChanged: (pressed) => setState(
                        () => _pressed = pressed ? area.label : null,
                      ),
                      splashFactory: NoSplash.splashFactory,
                      overlayColor: AppButtonStyles.plainWords.overlayColor,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
