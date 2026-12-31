import 'package:flutter/services.dart';

// Stops a phone box at the longest number the app accepts, so keep it in sync
// with AuthValidators.phone.
class PhoneInput extends TextInputFormatter {
  const PhoneInput();

  static const int maxLength = 20;
  static final TextInputFormatter _allowed = FilteringTextInputFormatter.allow(
    RegExp(r'[0-9+\s-]'),
  );

  static List<TextInputFormatter>? forType(TextInputType? type) =>
      type == TextInputType.phone ? const [PhoneInput()] : null;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final value = _allowed.formatEditUpdate(oldValue, newValue);
    // The + in front of a country code comes on top.
    final limit = maxLength + (value.text.startsWith('+') ? 1 : 0);
    return LengthLimitingTextInputFormatter(limit)
        .formatEditUpdate(oldValue, value);
  }
}
