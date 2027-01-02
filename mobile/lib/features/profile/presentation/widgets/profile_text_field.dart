import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/utils/phone_input.dart';
import '../../../../core/utils/text_breaks.dart';
import '../../../../core/widgets/field_label.dart';

const String _wordBreak = '\u200B';

// An email as typed, without the break points [breakableEmail] adds.
String plainEmail(String shown) => shown.replaceAll(_wordBreak, '');

// Keeps an email field's text breakable after "@" and ".", with the cursor
// in the same place among the letters, so a long address wraps there and
// never inside a word.
class EmailBreaks extends TextInputFormatter {
  const EmailBreaks();

  // Where [offset] in [shown] falls once the break points are redone.
  static int _mapped(String shown, int offset) {
    final before = plainEmail(
      shown.substring(0, offset.clamp(0, shown.length)),
    );
    return breakableEmail(before).length;
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var shown = newValue.text;
    var selection = newValue.selection;
    // Deleting only a break point deletes the letter before it instead, as
    // the user can't see the break point.
    if (plainEmail(shown) == plainEmail(oldValue.text) &&
        shown.length < oldValue.text.length &&
        selection.isValid &&
        selection.isCollapsed) {
      final at = selection.baseOffset.clamp(0, shown.length);
      final before = plainEmail(shown.substring(0, at));
      if (before.isNotEmpty) {
        final after = plainEmail(shown.substring(at));
        shown = before.substring(0, before.length - 1) + after;
        selection = TextSelection.collapsed(offset: before.length - 1);
      }
    }
    final text = breakableEmail(plainEmail(shown));
    if (!selection.isValid) {
      return TextEditingValue(text: text);
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection(
        baseOffset: _mapped(shown, selection.baseOffset),
        extentOffset: _mapped(shown, selection.extentOffset),
      ),
    );
  }
}

// A form field for the account pages. Its icons grow with the text, and a
// label word too wide for the field is drawn smaller rather than split.
// [email]: the address wraps only after "@" or "."; read it with
// [plainEmail]. [fitOneLine]: one line, a little smaller when it would not
// fit (never below 65%), for a phone number.
class ProfileTextField extends StatefulWidget {
  const ProfileTextField({
    super.key,
    required this.label,
    required this.controller,
    this.icon,
    this.helper,
    this.validator,
    this.keyboardType,
    this.isPassword = false,
    this.autofillHints,
    this.textInputAction = TextInputAction.next,
    this.multiline = false,
    this.fitOneLine = false,
    this.email = false,
    this.width,
  });

  final String label;
  final TextEditingController controller;
  final IconData? icon;
  final String? helper;
  final FormFieldValidator<String>? validator;
  final TextInputType? keyboardType;
  final bool isPassword;
  final Iterable<String>? autofillHints;
  final TextInputAction textInputAction;
  // Grows to as many lines as the value needs.
  final bool multiline;
  final bool fitOneLine;
  final bool email;
  // The field's width, measured from the screen when left out: a page's
  // width less its 24 dp sides. Dialogs pass theirs. (A LayoutBuilder can't
  // be used, as dialogs measure their content first.)
  final double? width;

  // An icon's box beside the words, growing with the icon.
  static double iconBox(BuildContext context) =>
      math.max(48, LargeText.icon(context, 24) + 24);

  // The words' room: the field less its icons, padding and the 4 dp gap the
  // field keeps on each side.
  static double wordsRoom(
    BuildContext context,
    double width, {
    required bool icon,
    required bool suffix,
  }) =>
      width -
      (icon ? iconBox(context) : 16) -
      (suffix ? iconBox(context) : 16) -
      8;

  static double _width(BuildContext context, String text, TextStyle? style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  // The value's font size so [text] fits one line in [room], or null when it
  // fits at the normal size. Never below 65% of it.
  static double? fittedFontSize(
    BuildContext context,
    String text,
    double room,
  ) {
    if (text.isEmpty || room <= 0) return null;
    final style = Theme.of(context).textTheme.bodyLarge;
    final base = style?.fontSize ?? 16;
    // Less the cursor.
    final space = room - 3;
    final needed = _width(context, text, style);
    if (needed <= space) return null;
    // The spacing between characters doesn't shrink with them.
    final spacing = MediaQuery.textScalerOf(context)
        .scale((style?.letterSpacing ?? 0) * text.length);
    return math.max(base * 0.65, base * (space - spacing) / (needed - spacing));
  }

  // The label's font size so its widest word fits [room], or null.
  static double? labelFontSize(
    BuildContext context,
    String label,
    double room,
  ) {
    final style = Theme.of(context).textTheme.bodyLarge;
    final base = style?.fontSize ?? 16;
    var widest = 0.0;
    for (final word in label.split(' ')) {
      widest = math.max(widest, _width(context, word, style));
    }
    if (widest <= room || room <= 0) return null;
    return base * room / widest * 0.95;
  }

  @override
  State<ProfileTextField> createState() => _ProfileTextFieldState();
}

class _ProfileTextFieldState extends State<ProfileTextField> {
  bool _obscured = true;
  final _focus = FocusNode();
  late bool _floats = widget.controller.text.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_changed);
    widget.controller.addListener(_changed);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _focus.dispose();
    super.dispose();
  }

  void _changed() {
    final floats = _focus.hasFocus || widget.controller.text.isNotEmpty;
    if (mounted && (widget.fitOneLine || floats != _floats)) {
      setState(() => _floats = floats);
    }
  }

  @override
  Widget build(BuildContext context) {
    final width =
        widget.width ?? MediaQuery.sizeOf(context).width - AppSpacing.lg * 2;
    final room = ProfileTextField.wordsRoom(
      context,
      width,
      icon: widget.icon != null,
      suffix: widget.isPassword,
    );
    return _field(
      context,
      widget.fitOneLine
          ? ProfileTextField.fittedFontSize(
              context,
              widget.controller.text,
              room,
            )
          : null,
      ProfileTextField.labelFontSize(context, widget.label, room),
    );
  }

  Widget _field(BuildContext context, double? fontSize, double? labelSize) {
    final iconSize = LargeText.icon(context, 24);
    final iconBox = BoxConstraints(
      minWidth: ProfileTextField.iconBox(context),
      minHeight: 48,
    );
    final grows = (widget.multiline || widget.email) && !widget.isPassword;
    return TextFormField(
      controller: widget.controller,
      focusNode: _focus,
      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
      validator: widget.validator,
      keyboardType: widget.multiline
          ? TextInputType.multiline
          : widget.email
          ? TextInputType.emailAddress
          : widget.keyboardType,
      inputFormatters: widget.email
          ? const [EmailBreaks()]
          : PhoneInput.forType(widget.keyboardType),
      obscureText: widget.isPassword && _obscured,
      autofillHints: widget.autofillHints,
      textInputAction: widget.textInputAction,
      maxLines: grows ? null : 1,
      minLines: 1,
      autocorrect: !widget.isPassword && !widget.email,
      enableSuggestions: !widget.isPassword && !widget.email,
      // Keeps the label above the cursor in view when the field scrolls up
      // for the keyboard.
      scrollPadding: const EdgeInsets.fromLTRB(20, 80, 20, 20),
      style: fontSize == null ? null : TextStyle(fontSize: fontSize),
      decoration: InputDecoration(
        label: FieldLabel(
          widget.label,
          floats: _floats,
          style: labelSize == null ? null : TextStyle(fontSize: labelSize),
        ),
        helperText: widget.helper,
        helperMaxLines: 3,
        errorMaxLines: 3,
        prefixIcon: widget.icon == null
            ? null
            : Icon(widget.icon, size: iconSize),
        prefixIconConstraints: iconBox,
        suffixIconConstraints: iconBox,
        suffixIcon: widget.isPassword
            ? IconButton(
                tooltip: _obscured ? 'Show password' : 'Hide password',
                iconSize: iconSize,
                icon: Icon(
                  _obscured
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
                onPressed: () => setState(() => _obscured = !_obscured),
              )
            : null,
      ),
    );
  }
}
