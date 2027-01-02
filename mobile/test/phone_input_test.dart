import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savespoon/core/utils/phone_input.dart';
import 'package:savespoon/core/widgets/app_text_field.dart';
import 'package:savespoon/features/auth/domain/auth_validators.dart';
import 'package:savespoon/features/listings/presentation/widgets/icon_text_field.dart';
import 'package:savespoon/features/profile/presentation/widgets/profile_text_field.dart';

void main() {
  String typed(String text) => const PhoneInput()
      .formatEditUpdate(
        TextEditingValue.empty,
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ),
      )
      .text;

  test('normal numbers are left as typed', () {
    for (final number in ['012-3456789', '+60 12-345 6789', '0123456789']) {
      expect(typed(number), number);
    }
  });

  test('stops at the longest number the app accepts', () {
    final plain = typed('0' * 40);
    final withCode = typed('+${'6' * 40}');
    expect(plain, '0' * 20);
    expect(withCode, '+${'6' * 20}');
    for (final longest in [plain, withCode]) {
      expect(AuthValidators.phone(longest), isNull);
      expect(AuthValidators.phone('${longest}1'), isNotNull);
    }
  });

  test('leaves out letters and other signs, as in a pasted number', () {
    expect(typed('Tel: (012) 345-6789'), ' 012 345-6789');
    expect(AuthValidators.phone(typed('Tel: (012) 345-6789')), isNull);
  });

  final fields =
      <String, Widget Function(TextEditingController, TextInputType)>{
        'sign-up': (controller, type) => AppTextField(
          label: 'Box',
          icon: Icons.phone_outlined,
          controller: controller,
          keyboardType: type,
        ),
        'Edit Account Details': (controller, type) => ProfileTextField(
          label: 'Box',
          icon: Icons.phone_outlined,
          controller: controller,
          keyboardType: type,
        ),
        'stall set-up': (controller, type) => IconTextField(
          label: 'Box',
          icon: Icons.phone_outlined,
          controller: controller,
          keyboardType: type,
        ),
      };
  for (final MapEntry(key: name, value: build) in fields.entries) {
    testWidgets('only the phone box is limited, on $name', (tester) async {
      for (final (type, expected) in [
        (TextInputType.phone, '1' * 20),
        (TextInputType.text, 'a${'1' * 30}'),
      ]) {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(key: UniqueKey(), body: build(controller, type)),
          ),
        );
        await tester.enterText(find.byType(EditableText), 'a${'1' * 30}');
        expect(controller.text, expected);
      }
    });
  }
}
