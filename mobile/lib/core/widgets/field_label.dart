import 'package:flutter/material.dart';

// A text box's label: up to two lines while it rests in the box, one line once
// it floats above the value, a little smaller when it has to be, so it never
// runs onto the value.
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key, required this.floats, this.style});

  final String text;
  final bool floats;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => floats
      ? FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(text, maxLines: 1, style: style),
        )
      : Text(text, maxLines: 2, style: style);
}
