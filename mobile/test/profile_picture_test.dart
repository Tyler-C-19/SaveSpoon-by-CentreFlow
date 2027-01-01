import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savespoon/features/home/presentation/widgets/role_shell.dart';
import 'package:savespoon/features/listings/presentation/widgets/listing_image.dart';
import 'package:savespoon/features/profile/presentation/widgets/profile_avatar.dart';

import 'helpers.dart';

const _url = 'https://photos.test/me.png';

final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
  'WjR9awAAAABJRU5ErkJggg==',
);

void _servePictures(ImageProvider Function(String url) provider) {
  final before = listingPhotoProvider;
  listingPhotoProvider = provider;
  addTearDown(() => listingPhotoProvider = before);
}

Finder _inChip(Finder finder) =>
    find.descendant(of: find.byType(ProfileChip), matching: finder);

Finder _inAvatar(Finder finder) =>
    find.descendant(of: find.byType(ProfileAvatar), matching: finder);

Future<FakeTokenStorage> _start(
  WidgetTester tester, {
  Map<String, dynamic> saved = const {},
  Map<String, dynamic> fresh = const {},
  Completer<void>? holdProfile,
}) async {
  final storage = FakeTokenStorage(
    token: 'saved',
    userJson: jsonEncode({...userJson, ...saved}),
  );
  await startApp(
    tester,
    storage: storage,
    onRequest: (request) async {
      if (request.url.path == '/api/auth/me') {
        return jsonResponse({
          'user': {...userJson, ...saved},
        });
      }
      if (request.url.path == '/api/users/me') {
        await holdProfile?.future;
        return jsonResponse({
          'user': {...userJson, ...fresh},
        });
      }
      return jsonResponse({'error': 'Not found'}, 404);
    },
  );
  return storage;
}

void main() {
  testWidgets('the header shows the picture instead of the initials', (
    tester,
  ) async {
    _servePictures((_) => MemoryImage(_pixel));
    await _start(tester, saved: {'photoUrl': _url});
    await tester.runAsync(
      () => precacheImage(
        MemoryImage(_pixel),
        tester.element(find.byType(ProfileChip)),
      ),
    );
    await tester.pumpAndSettle();
    expect(_inChip(find.byType(Image)), findsOneWidget);
    // The green circle shows as a ring around the picture.
    final circle = find.byWidgetPredicate(
      (w) =>
          w is Container &&
          w.decoration is BoxDecoration &&
          (w.decoration! as BoxDecoration).shape == BoxShape.circle,
    );
    final picture = tester.getRect(_inChip(find.byType(Image)));
    final ring = tester.getRect(_inChip(circle));
    expect(picture.center, ring.center);
    expect(ring.width - picture.width, closeTo(4, 0.5));
    expect(
      _inChip(find.text(initialsOf(userJson['name'] as String))),
      findsNothing,
    );
  });

  testWidgets('the header keeps the initials without a picture or when it '
      'fails', (tester) async {
    final initials = initialsOf(userJson['name'] as String);
    await _start(tester);
    expect(_inChip(find.text(initials)), findsOneWidget);
    expect(_inChip(find.byType(Image)), findsNothing);

    // Test pictures over the network always fail.
    await tester.pumpWidget(const SizedBox());
    await _start(tester, saved: {'photoUrl': _url});
    await tester.pumpAndSettle();
    expect(_inChip(find.text(initials)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('My Profile shows the picture before the profile has loaded', (
    tester,
  ) async {
    final asked = <String>[];
    _servePictures((url) {
      asked.add(url);
      return MemoryImage(_pixel);
    });
    final hold = Completer<void>();
    await _start(
      tester,
      saved: {'photoUrl': _url},
      fresh: {'photoUrl': _url},
      holdProfile: hold,
    );
    await tester.runAsync(
      () => precacheImage(
        MemoryImage(_pixel),
        tester.element(find.byType(ProfileChip)),
      ),
    );
    await tester.tap(find.byType(ProfileChip));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(_inAvatar(find.byType(Image)), findsOneWidget);
    expect(_inAvatar(find.byType(CircularProgressIndicator)), findsNothing);
    expect(asked.toSet(), {_url});
    hold.complete();
    await tester.pumpAndSettle();
    expect(_inAvatar(find.byType(Image)), findsOneWidget);
  });

  testWidgets('a picture set on another phone reaches the header', (
    tester,
  ) async {
    _servePictures((_) => MemoryImage(_pixel));
    final storage = await _start(tester, fresh: {'photoUrl': _url});
    await tester.runAsync(
      () => precacheImage(
        MemoryImage(_pixel),
        tester.element(find.byType(ProfileChip)),
      ),
    );
    expect(_inChip(find.byType(Image)), findsNothing);
    await tester.tap(find.byType(ProfileChip));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(jsonDecode(storage.userJson!)['photoUrl'], _url);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(_inChip(find.byType(Image)), findsOneWidget);
  });
}
