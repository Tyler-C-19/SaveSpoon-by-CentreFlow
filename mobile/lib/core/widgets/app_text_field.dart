import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../utils/large_text.dart';
import '../utils/phone_input.dart';
import 'field_label.dart';

class AppTextField extends StatefulWidget {
  const AppTextField({
    super.key,
    required this.label,
    required this.controller,
    this.icon,
    this.hint,
    this.helper,
    this.validator,
    this.keyboardType,
    this.isPassword = false,
    this.autofillHints,
    this.textInputAction = TextInputAction.next,
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
  });

  final String label;
  final TextEditingController controller;
  final IconData? icon;
  final String? hint;
  final String? helper;
  final FormFieldValidator<String>? validator;
  final TextInputType? keyboardType;
  final bool isPassword;
  final Iterable<String>? autofillHints;
  final TextInputAction textInputAction;
  final int? maxLines;
  final int? minLines;
  // Stops typing at this many characters and shows a live count.
  final int? maxLength;

  @override
  State<AppTextField> createState() => _AppTextFieldState();
}

class _AppTextFieldState extends State<AppTextField> {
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
  void didUpdateWidget(AppTextField old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
      _floats = _focus.hasFocus || widget.controller.text.isNotEmpty;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _focus.dispose();
    super.dispose();
  }

  void _changed() {
    final floats = _focus.hasFocus || widget.controller.text.isNotEmpty;
    if (mounted && floats != _floats) setState(() => _floats = floats);
  }

  // The field's width on a page with 24 dp sides; the label's longest word
  // must fit in it beside the icons. Measured from the screen, as fields
  // also sit in IntrinsicHeight, which can't measure a LayoutBuilder.
  double _iconSize(BuildContext context) {
    final grown = LargeText.icon(context, 24);
    final boxes = (widget.icon == null ? 0 : 1) + (widget.isPassword ? 1 : 0);
    if (boxes == 0) return grown;
    var widest = 0.0;
    for (final word in widget.label.split(' ')) {
      final painter = TextPainter(
        text: TextSpan(
          text: word,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    final field = MediaQuery.sizeOf(context).width - 48;
    final room = (field - widest - 24) / boxes - 24;
    return room.clamp(24.0, grown);
  }

  @override
  Widget build(BuildContext context) {
    // The field sets its icons' size itself, so they're grown with the text
    // here, in a box that grows with them, but never so far that a word of
    // the label no longer fits beside them.
    final iconSize = _iconSize(context);
    final iconBox = BoxConstraints(
      minWidth: iconSize + 24,
      minHeight: iconSize + 24,
    );
    return TextFormField(
      controller: widget.controller,
      focusNode: _focus,
      // A tap anywhere but a text box puts the keyboard away.
      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
      validator: widget.validator,
      keyboardType: widget.keyboardType,
      inputFormatters: PhoneInput.forType(widget.keyboardType),
      obscureText: widget.isPassword && _obscured,
      autofillHints: widget.autofillHints,
      textInputAction: widget.textInputAction,
      maxLines: widget.isPassword ? 1 : widget.maxLines,
      minLines: widget.minLines,
      maxLength: widget.maxLength,
      autocorrect: !widget.isPassword,
      // Room above the field for its floating label when it scrolls into
      // view.
      scrollPadding: EdgeInsets.fromLTRB(
        20,
        LargeText.gap(context, 40),
        20,
        20,
      ),
      enableSuggestions: !widget.isPassword,
      decoration: InputDecoration(
        label: FieldLabel(widget.label, floats: _floats),
        hintText: widget.hint,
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
