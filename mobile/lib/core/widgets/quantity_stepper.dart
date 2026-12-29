import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../utils/large_text.dart';

// Less, the number and More always stay on one line: the buttons keep a
// 48 dp tap area but no extra padding, and the number box is only as wide as
// three digits. With [expand] it fills the width it is given.
class QuantityStepper extends StatefulWidget {
  const QuantityStepper({
    super.key,
    required this.value,
    required this.max,
    required this.onChanged,
    this.expand = false,
  });

  static const double buttonSize = 48;

  final int value;
  final int max;
  final ValueChanged<int>? onChanged;
  final bool expand;

  // How wide the stepper is at the current text size, when not expanded.
  static double widthOf(BuildContext context) =>
      buttonSize * 2 + _fieldWidth(context);

  static double _fieldWidth(BuildContext context) {
    final painter = TextPainter(
      text: TextSpan(
        text: '888',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width + AppSpacing.sm;
    painter.dispose();
    return width < 48 ? 48 : width;
  }

  // Tall enough for the number at large text, never under the tap area.
  static double _fieldHeight(BuildContext context) {
    final style = Theme.of(context).textTheme.titleMedium;
    final line =
        MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 16) *
        (style?.height ?? 1.5);
    return math.max(buttonSize, line + AppSpacing.xs);
  }

  @override
  State<QuantityStepper> createState() => _QuantityStepperState();
}

class _QuantityStepperState extends State<QuantityStepper> {
  late final TextEditingController _text = TextEditingController(
    text: '${widget.value}',
  );
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
  }

  @override
  void didUpdateWidget(QuantityStepper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && _text.text != '${widget.value}') {
      _text.text = '${widget.value}';
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _commit() {
    final change = widget.onChanged;
    final typed = int.tryParse(_text.text);
    if (change == null || typed == widget.value) {
      _text.text = '${widget.value}';
      return;
    }
    if (typed == null || typed < 1 || typed > widget.max) {
      _text.text = '${widget.value}';
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('Enter a number from 1 to ${widget.max}.')),
        );
      return;
    }
    change(typed);
  }

  @override
  Widget build(BuildContext context) {
    final change = widget.onChanged;
    final value = widget.value;
    final iconSize = LargeText.buttonIcon(context);
    const tap = BoxConstraints.tightFor(
      width: QuantityStepper.buttonSize,
      height: QuantityStepper.buttonSize,
    );
    final field = SizedBox(
      width: widget.expand ? null : QuantityStepper._fieldWidth(context),
      height: QuantityStepper._fieldHeight(context),
      child: TextField(
        // Fills the box, so the number is centred between the buttons.
        expands: true,
        maxLines: null,
        textAlignVertical: TextAlignVertical.center,
        key: const ValueKey('quantity-field'),
        controller: _text,
        focusNode: _focus,
        enabled: change != null,
        textAlign: TextAlign.center,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(3),
        ],
        style: Theme.of(context).textTheme.titleMedium,
        decoration: const InputDecoration(
          isDense: true,
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          contentPadding: EdgeInsets.zero,
        ),
        onTap: () => _text.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _text.text.length,
        ),
        onSubmitted: (_) => _focus.unfocus(),
        onTapOutside: (_) => _focus.unfocus(),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.field,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Less',
            padding: EdgeInsets.zero,
            constraints: tap,
            iconSize: iconSize,
            icon: const Icon(Icons.remove),
            onPressed: change != null && value > 1
                ? () => change(value - 1)
                : null,
          ),
          if (widget.expand) Expanded(child: field) else field,
          IconButton(
            tooltip: 'More',
            padding: EdgeInsets.zero,
            constraints: tap,
            iconSize: iconSize,
            icon: const Icon(Icons.add),
            onPressed: change != null && value < widget.max
                ? () => change(value + 1)
                : null,
          ),
        ],
      ),
    );
  }
}
