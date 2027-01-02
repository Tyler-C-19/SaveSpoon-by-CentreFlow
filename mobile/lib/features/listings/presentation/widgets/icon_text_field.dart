import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/utils/phone_input.dart';
import '../../../../core/widgets/field_label.dart';

// A form text box with its icon grown with the text and level with the first
// line, however many lines the value wraps to. A label too long to float on
// one line sits above a one-line box instead, so it never runs onto the
// value; a box of several lines has the room for it. An
// empty box of several lines has its icon and label in the middle, until it is
// tapped.
// With [fitOneLine] a value that won't fit its one line is drawn a little
// smaller instead of being cut or broken, such as a phone number.
class IconTextField extends StatefulWidget {
  const IconTextField({
    super.key,
    required this.label,
    required this.controller,
    this.icon,
    this.fieldKey,
    this.helper,
    this.validator,
    this.keyboardType,
    this.textInputAction = TextInputAction.next,
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
    this.errorMaxLines = 10,
    this.fitOneLine = false,
  });

  final String label;
  final TextEditingController controller;
  final IconData? icon;
  final GlobalKey<FormFieldState<String>>? fieldKey;
  final String? helper;
  final FormFieldValidator<String>? validator;
  final TextInputType? keyboardType;
  final TextInputAction textInputAction;
  final int maxLines;
  final int? minLines;
  final int? maxLength;
  final int errorMaxLines;
  final bool fitOneLine;

  // The width the decoration takes beside the typed text: the icon's box,
  // its gap and the end padding.
  static double sideRoom(BuildContext context, {required bool hasIcon}) =>
      (hasIcon ? iconBox(context) + 4 : 20) + 20;

  static double iconBox(BuildContext context) =>
      math.max(48, LargeText.icon(context, 24) + 16);

  // Whether two one-line boxes with an icon fit side by side in [width] with
  // [sample] on one line in each, such as the pickup Start and End times.
  static bool pairFits(BuildContext context, double width, String sample) {
    if (LargeText.isLarge(context)) return false;
    final painter = TextPainter(
      text: TextSpan(
        text: sample,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final needed = painter.width + sideRoom(context, hasIcon: true) + 3;
    painter.dispose();
    return needed <= (width - AppSpacing.sm) / 2;
  }

  @override
  State<IconTextField> createState() => _IconTextFieldState();
}

class _IconTextFieldState extends State<IconTextField> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    if (widget.maxLines > 1) _focus.addListener(_changed);
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(IconTextField old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _focus.dispose();
    super.dispose();
  }

  void _changed() {
    if ((widget.maxLines > 1 || widget.fitOneLine) && mounted) {
      setState(() {});
    }
  }

  TextPainter _painter(String text, TextStyle? style, {int? maxLines}) =>
      TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: maxLines,
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inputStyle = theme.textTheme.bodyLarge;
    return LayoutBuilder(
      builder: (context, constraints) {
        final room =
            constraints.maxWidth -
            IconTextField.sideRoom(context, hasIcon: widget.icon != null);
        final label = widget.label;
        final floating = _painter(label, theme.textTheme.bodySmall, maxLines: 1)
          ..layout();
        final labelInside = widget.maxLines > 1 || floating.width <= room;
        floating.dispose();
        // The decoration centres its icon on the whole box, so a value on
        // more lines pads the icon's bottom by those lines to keep it on the
        // first.
        var extraLines = 0;
        var lineHeight = 0.0;
        if (widget.maxLines > 1 && widget.icon != null) {
          final painter = _painter(widget.controller.text, inputStyle)
            // Less the caret's room at the end of each line.
            ..layout(maxWidth: math.max(1, room - 3));
          // Without [minLines] the box is always [maxLines] tall.
          final minLines = widget.minLines ?? widget.maxLines;
          final shown = math.min(
            math.max(painter.computeLineMetrics().length, minLines),
            widget.maxLines,
          );
          lineHeight = painter.preferredLineHeight;
          painter.dispose();
          extraLines = shown - 1;
        }
        final centred =
            labelInside && widget.controller.text.isEmpty && !_focus.hasFocus;
        final icon = widget.icon;
        final field = TextFormField(
          key: widget.fieldKey,
          controller: widget.controller,
          focusNode: _focus,
          onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          validator: widget.validator,
          keyboardType: widget.keyboardType,
          inputFormatters: PhoneInput.forType(widget.keyboardType),
          textInputAction: widget.textInputAction,
          minLines: widget.minLines,
          maxLines: widget.maxLines,
          maxLength: widget.maxLength,
          decoration: InputDecoration(
            label: labelInside
                ? FieldLabel(
                    label,
                    floats:
                        _focus.hasFocus || widget.controller.text.isNotEmpty,
                  )
                : null,
            helperText: widget.helper,
            helperMaxLines: 3,
            errorMaxLines: widget.errorMaxLines,
            prefixIconConstraints: BoxConstraints(
              minWidth: IconTextField.iconBox(context),
              minHeight: 48,
            ),
            prefixIcon: icon == null
                ? null
                : AnimatedPadding(
                    // In step with the label moving up.
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 167),
                    curve: Curves.fastOutSlowIn,
                    padding: EdgeInsets.only(
                      bottom: centred ? 0 : extraLines * lineHeight,
                    ),
                    child: Icon(icon, size: LargeText.icon(context, 24)),
                  ),
          ),
        );
        Widget box = field;
        if (widget.fitOneLine) {
          final painter = _painter(
            widget.controller.text,
            inputStyle,
            maxLines: 1,
          )..layout();
          final width = painter.width;
          painter.dispose();
          final scale = LargeText.scaleOf(context);
          if (width > room - 3 && width > 0) {
            box = MediaQuery.withClampedTextScaling(
              maxScaleFactor: math.max(1, scale * (room - 3) / width),
              child: field,
            );
          }
        }
        if (labelInside) return box;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeSemantics(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Semantics(label: label, child: box),
          ],
        );
      },
    );
  }
}
