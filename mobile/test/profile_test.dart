import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:savespoon/features/home/presentation/widgets/role_shell.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/core/utils/text_breaks.dart';
import 'package:savespoon/core/widgets/scroll_edge_fade.dart';
import 'package:savespoon/features/auth/data/auth_repository.dart';
import 'package:savespoon/features/map/data/position_source.dart';
import 'package:savespoon/features/auth/presentation/pages/login_page.dart';
import 'package:savespoon/features/auth/presentation/providers/auth_provider.dart';
import 'package:savespoon/features/notifications/data/notification_repository.dart';
import 'package:savespoon/features/notifications/data/push_platform.dart';
import 'package:savespoon/features/notifications/domain/app_notification.dart';
import 'package:savespoon/features/notifications/presentation/providers/notifications_controller.dart';
import 'package:savespoon/features/orders/data/order_repository.dart';
import 'package:savespoon/features/profile/data/photo_picker.dart';
import 'package:savespoon/features/profile/data/profile_repository.dart';
import 'package:savespoon/features/profile/domain/photo_crop.dart';
import 'package:savespoon/features/profile/domain/user_profile.dart';
import 'package:savespoon/features/profile/presentation/pages/change_password_page.dart';
import 'package:savespoon/features/profile/presentation/pages/edit_details_page.dart';
import 'package:savespoon/features/profile/presentation/pages/edit_picture_page.dart';
import 'package:savespoon/features/profile/presentation/widgets/picture_framer.dart';
import 'package:savespoon/features/profile/presentation/widgets/delete_account_flow.dart';
import 'package:savespoon/features/profile/domain/food_prefs.dart';
import 'package:savespoon/features/auth/presentation/widgets/terms_links.dart';
import 'package:savespoon/features/profile/presentation/pages/food_prefs_page.dart';
import 'package:savespoon/features/profile/presentation/widgets/location_change_dialog.dart';
import 'package:savespoon/features/profile/presentation/widgets/profile_avatar.dart';
import 'package:savespoon/features/seller_profile/data/location_service.dart';
import 'package:savespoon/features/seller_profile/data/vendor_repository.dart';
import 'package:savespoon/features/seller_profile/domain/geo_point.dart';
import 'package:savespoon/features/seller_profile/domain/vendor_profile.dart';
import 'package:savespoon/features/seller_profile/presentation/pages/vendor_setup_page.dart';
import 'package:savespoon/features/seller_profile/presentation/widgets/verification_card.dart';

import 'helpers.dart';

class _TappedPush extends NoPush {
  final taps = StreamController<PushMessage>.broadcast();

  @override
  Stream<PushMessage> get opened => taps.stream;
}

class _RegisteredPush extends NoPush {
  const _RegisteredPush();

  @override
  Future<bool> start() async => true;

  @override
  Future<String?> token() async => 'phone-token';
}

Future<void> tapButton(WidgetTester tester, String label) async {
  // Lets buttons pick up the latest typing first.
  await tester.pump();
  final button = find.ancestor(
    of: find.text(label),
    matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
  );
  await tester.ensureVisible(button.last);
  await tester.tap(button.last);
  await tester.pumpAndSettle();
}

Finder field(String label) => find.widgetWithText(TextFormField, label);

// Delete Account sits at the bottom of Edit Account Details.
Future<void> openDeleteAccount(WidgetTester tester) async {
  await openEditDetails(tester);
  await tapButton(tester, 'Delete Account');
}

// Scrolls My Profile down to the Account Details pencil if needed, then taps it.
Future<void> openEditDetails(WidgetTester tester) async {
  final edit = find.byTooltip('Edit account details');
  await tester.scrollUntilVisible(
    edit,
    200,
    scrollable: find
        .descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        )
        .first,
  );
  // Up to the top, clear of the floating nav bar.
  await tester.ensureVisible(edit);
  await tester.pumpAndSettle();
  await tester.tap(edit);
  await tester.pumpAndSettle();
}

const vendorJson = {
  'stallName': 'Warung Test',
  'phone': '012-3456789',
  'address': 'Cafeteria A, UTM Skudai',
  'description': 'Rice and noodles',
  'location': {
    'type': 'Point',
    'coordinates': [103.6385, 1.559],
  },
  'placeId': 'place-1',
};

// A small stand-in for the profile endpoints.
class FakeServer {
  FakeServer({
    this.role = 'customer',
    this.hasPassword = true,
    this.isGoogleLinked = false,
    this.summary = const {
      'listingCount': 0,
      'activeListingCount': 0,
      'activeOrderCount': 0,
    },
  });

  final String role;
  final bool hasPassword;
  final bool isGoogleLinked;
  bool photoUploads = true;
  bool profileDown = false;
  bool foodPrefsDown = false;
  // Saving details is refused for too many tries.
  bool saveLimited = false;
  Map<String, dynamic> foodPrefs = {'halalOnly': false, 'avoid': <String>[]};
  // When set, reading the profile waits for it, to see the page while it loads.
  Completer<void>? profileGate;
  String? lockedUntil;
  Map<String, dynamic> photo = {};
  Map<String, dynamic> summary;
  final List<http.Request> requests = [];
  late Map<String, dynamic> user = {
    ...userJson,
    'role': role,
    'phone': '012-3456789',
    'hasVendorProfile': role == 'vendor',
  };

  Map<String, dynamic> get profile => {
    ...user,
    'hasPassword': hasPassword,
    'isGoogleLinked': isGoogleLinked,
    'lockedUntil': ?lockedUntil,
    ...photo,
    if (role == 'vendor') 'vendor': vendorJson,
    'foodPrefs': foodPrefs,
  };

  // Changes wait for this while it is set, like a slow server.
  Completer<void>? holdChanges;
  // The listing count waits for this while it is set.
  Completer<void>? summaryGate;
  // Once deleted, the account's session is refused.
  bool deleted = false;

  Future<http.Response> handle(http.Request request) async {
    requests.add(request);
    if (request.method != 'GET') await holdChanges?.future;
    final path = request.url.path;
    final isJson = request.headers['content-type']?.contains('json') ?? false;
    final body = isJson && request.body.isNotEmpty
        ? jsonDecode(request.body)
        : <String, dynamic>{};

    if (deleted) return jsonResponse({'error': 'Expired'}, 401);
    if (path == '/api/notifications/devices') return jsonResponse({'ok': true});
    if (path == '/api/auth/me') return jsonResponse({'user': user});
    if (path == '/api/users/me/summary') {
      await summaryGate?.future;
      return jsonResponse(summary);
    }
    if (path == '/api/users/me/food-preferences' && request.method == 'PUT') {
      if (foodPrefsDown) {
        return jsonResponse({'error': "Couldn't save. Try again."}, 500);
      }
      foodPrefs = {...body as Map<String, dynamic>};
      return jsonResponse({'foodPrefs': foodPrefs});
    }
    if (path == '/api/users/me' && request.method == 'GET') {
      if (profileDown) return http.Response('<html>Unavailable</html>', 503);
      await profileGate?.future;
      return jsonResponse({'user': profile});
    }
    if (path == '/api/users/me' && request.method == 'PATCH') {
      if (saveLimited) {
        return jsonResponse({'error': 'Too many tries. Try again later.'}, 429);
      }
      user = {...user, ...body as Map<String, dynamic>};
      return jsonResponse({'user': profile});
    }
    if (path == '/api/users/me' && request.method == 'DELETE') {
      if (body['password'] == 'wrongpass1') {
        return jsonResponse({
          'error': 'Your password is incorrect. 2 tries left.',
          'code': 'WRONG_PASSWORD',
        }, 400);
      }
      if (body['password'] == 'lockedout1') {
        return jsonResponse({
          'error': 'Too many wrong tries. Try again in 15 minutes.',
          'code': 'TOO_MANY_TRIES',
        }, 429);
      }
      deleted = true;
      return jsonResponse({'message': 'Your account has been deleted.'});
    }
    if (path == '/api/users/me/photo' &&
        request.method == 'PUT' &&
        photoUploads) {
      photo = {
        'photoUrl': 'https://example.com/framed.jpg',
        'photoOriginalUrl': 'https://example.com/original.jpg',
        'photoCrop': {'x': 0, 'y': 0, 'width': 1, 'height': 1},
      };
      return jsonResponse({'user': profile});
    }
    if (path == '/api/users/me/photo' && request.method == 'PATCH') {
      photo = {...photo, 'photoCrop': body['crop']};
      return jsonResponse({'user': profile});
    }
    if (path == '/api/users/me/email' && request.method == 'DELETE') {
      return jsonResponse({'user': profile});
    }
    if (path == '/api/vendors/me' && request.method == 'PUT') {
      return jsonResponse({'vendor': vendorJson, 'listingsUpdated': 3});
    }
    if (path == '/api/users/me/password') {
      if (body['currentPassword'] != 'oldpass123') {
        return jsonResponse({
          'error': 'Your current password is incorrect.',
          'code': 'WRONG_PASSWORD',
        }, 400);
      }
      return jsonResponse({
        'token': 'new-token',
        'message': 'Password changed.',
      });
    }
    if (path == '/api/users/me/email' &&
        request.method == 'POST' &&
        body['currentPassword'] == 'lockedout1') {
      lockedUntil = DateTime.now()
          .add(const Duration(minutes: 15))
          .toIso8601String();
      return jsonResponse({
        'error': 'Too many wrong tries. Try again in 15 minutes.',
        'code': 'TOO_MANY_TRIES',
      }, 429);
    }
    if (path == '/api/users/me/email' && request.method == 'POST') {
      return jsonResponse({
        'pendingEmail': body['newEmail'],
        'emailSent': true,
      });
    }
    if (path == '/api/users/me/email/verify') {
      if (body['code'] != '123456') {
        return jsonResponse({'error': 'That code is wrong.'}, 400);
      }
      user = {...user, 'email': 'new@example.com'};
      return jsonResponse({'user': profile});
    }
    return jsonResponse({'error': 'Not found'}, 404);
  }

  http.Request? last(String method, String path) => requests
      .lastWhere(
        (r) => r.method == method && r.url.path == path,
        orElse: () => http.Request('NONE', Uri()),
      )
      .let((r) => r.method == 'NONE' ? null : r);
}

extension<T> on T {
  R let<R>(R Function(T) f) => f(this);
}

Future<FakeTokenStorage> openProfile(
  WidgetTester tester,
  FakeServer server, {
  PositionSource? positionSource,
  PushPlatform? push,
}) async {
  final storage = FakeTokenStorage(
    token: 'saved',
    userJson: jsonEncode(server.user),
  );
  await startApp(
    tester,
    storage: storage,
    onRequest: server.handle,
    positionSource: positionSource,
    push: push,
  );
  await tester.tap(find.byType(ProfileChip));
  await tester.pumpAndSettle();
  return storage;
}

// Discard is red, like other actions that throw work away.
void expectDiscardIsRed(WidgetTester tester) {
  final discard = tester.widget<ButtonStyleButton>(
    find.ancestor(
      of: find.text('Discard'),
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    ),
  );
  expect(
    discard.style?.foregroundColor?.resolve({}),
    Theme.of(tester.element(find.text('Discard'))).colorScheme.error,
  );
}

const frameChoice = PhotoCrop(x: 0.1, y: 0, width: 0.75, height: 1);

Future<Size?> fakeSize(BuildContext context, ImageProvider image) async =>
    const Size(1000, 800);

const savedPhoto = {
  'photoUrl': 'https://example.com/framed.jpg',
  'photoOriginalUrl': 'https://example.com/original.jpg',
  'photoCrop': {'x': 0, 'y': 0, 'width': 1, 'height': 1},
};

class FakePhotoPicker implements PhotoPicker {
  FakePhotoPicker(this.photo);

  final PickedPhoto? photo;
  PhotoSource? source;

  @override
  Future<PickedPhoto?> pick(PhotoSource source) async {
    this.source = source;
    return photo;
  }
}

class HereLocation implements LocationService {
  @override
  Future<GeoPoint?> currentLocation() async => const GeoPoint(1.561, 103.641);

  @override
  Future<String?> addressAt(GeoPoint point) async => 'Arked Meranti, Skudai';
}

class NoLocation implements LocationService {
  @override
  Future<GeoPoint?> currentLocation() async => null;

  @override
  Future<String?> addressAt(GeoPoint point) async => 'Arked Meranti, Skudai';
}

Widget fakeMap(
  BuildContext context,
  GeoPoint target,
  GeoPoint? pin,
  ValueChanged<GeoPoint> onTap,
) => TextButton(
  onPressed: () => onTap(const GeoPoint(1.56, 103.64)),
  child: const Text('map'),
);

class Result<T> {
  T? value;
}

// Like pumpAlone, and also keeps what the page closes with.
Future<Result<Object?>> pumpAloneForResult(
  WidgetTester tester,
  FakeServer server,
  Widget page,
) async {
  final result = Result<Object?>();
  await pumpAlone(
    tester,
    server,
    page,
    onClosed: (value) => result.value = value,
  );
  return result;
}

// Builds a page with the real repositories over a fake server.
Future<AuthProvider> pumpAlone(
  WidgetTester tester,
  FakeServer server,
  Widget page, {
  void Function(Object?)? onClosed,
}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final storage = FakeTokenStorage(
    token: 'saved',
    userJson: jsonEncode(server.user),
  );
  final api = ApiClient(
    client: MockClient(server.handle),
    tokenReader: storage.readToken,
  );
  final auth = AuthProvider()
    ..attach(AuthRepository(api: api, storage: storage), FakeGoogleAuth());
  await auth.restoreSession();

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        Provider<VendorRepository>.value(value: VendorRepository(api)),
        Provider<ProfileRepository>.value(value: ProfileRepository(api)),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                final value = await Navigator.push(
                  context,
                  MaterialPageRoute<Object?>(builder: (_) => page),
                );
                onClosed?.call(value);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return auth;
}

void main() {
  group('AC1 profile tab', () {
    testWidgets('shows account details, password and the buttons', (
      tester,
    ) async {
      await openProfile(tester, FakeServer());

      expect(find.text('Test Person'), findsWidgets);
      expect(find.text('Customer'), findsOneWidget);
      expect(find.text(breakableEmail('person@example.com')), findsOneWidget);
      expect(find.text('012-3456789'), findsOneWidget);
      expect(find.text('Change Password'), findsOneWidget);
      // A page of its own with a back arrow, like Notifications.
      expect(find.widgetWithText(AppBar, 'My Profile'), findsOneWidget);
      expect(find.byType(BackButton), findsOneWidget);
      expect(find.text('Log Out'), findsOneWidget);
      // Delete Account moved to Edit Account Details.
      expect(find.text('Delete Account'), findsNothing);
      expect(find.text('Stall Details'), findsNothing);
    });

    testWidgets('a Google-only account shows it has no password', (
      tester,
    ) async {
      await openProfile(
        tester,
        FakeServer(hasPassword: false, isGoogleLinked: true),
      );

      expect(find.text('Signed in with Google, no password.'), findsOneWidget);
      expect(find.text('Change Password'), findsNothing);
      expect(find.textContaining('linked to Google'), findsOneWidget);
    });

    testWidgets('a vendor also sees the business section', (tester) async {
      await openProfile(tester, FakeServer(role: 'vendor'));

      expect(find.text('Vendor'), findsOneWidget);
      expect(find.text('Stall Details'), findsOneWidget);
      expect(find.text('Stall name'), findsOneWidget);
      expect(find.text('Warung Test'), findsOneWidget);
      expect(find.text('Cafeteria A, UTM Skudai'), findsOneWidget);
      expect(find.text('Rice and noodles'), findsOneWidget);
    });

    testWidgets('a vendor sees a placeholder where the verification loads', (
      tester,
    ) async {
      final server = FakeServer(role: 'vendor')..profileGate = Completer();
      final storage = FakeTokenStorage(
        token: 'saved',
        userJson: jsonEncode(server.user),
      );
      await startApp(tester, storage: storage, onRequest: server.handle);
      await tester.tap(find.byType(ProfileChip));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      final placeholder = find.byType(VerificationCardPlaceholder);
      expect(placeholder, findsOneWidget);
      expect(find.byType(VerificationCard), findsNothing);
      final detailsTop = tester.getTopLeft(find.text('Account Details')).dy;

      server.profileGate!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      // The card eases in over the placeholder, which stays until it's done.
      expect(placeholder, findsOneWidget);
      expect(find.byType(VerificationCard), findsOneWidget);
      await tester.pumpAndSettle();
      expect(placeholder, findsNothing);
      expect(find.byType(VerificationCard), findsOneWidget);
      // The details stay about where they were: no full card's height jump.
      final moved = tester.getTopLeft(find.text('Account Details')).dy;
      expect((moved - detailsTop).abs(), lessThan(30));
    });

    testWidgets('a customer gets no verification placeholder', (tester) async {
      final server = FakeServer()..profileGate = Completer();
      final storage = FakeTokenStorage(
        token: 'saved',
        userJson: jsonEncode(server.user),
      );
      await startApp(tester, storage: storage, onRequest: server.handle);
      await tester.tap(find.byType(ProfileChip));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(VerificationCardPlaceholder), findsNothing);
      server.profileGate!.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('Log out returns to login', (tester) async {
      final storage = await openProfile(tester, FakeServer());
      await tapButton(tester, 'Log Out');
      // Asks first; Cancel keeps the session.
      expect(find.text('Log Out?'), findsOneWidget);
      await tapButton(tester, 'Cancel');
      expect(storage.token, isNotNull);
      await tapButton(tester, 'Log Out');
      await tester.tap(find.byKey(const ValueKey('confirm-log-out')));
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsOneWidget);
      expect(storage.token, isNull);
    });
  });

  group('AC2 edit details and photo', () {
    testWidgets('saves name and phone and updates the profile', (tester) async {
      final server = FakeServer();
      final storage = await openProfile(tester, server);

      await tester.tap(find.byTooltip('Edit account details'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Full name'), '  New Name ');
      await tester.enterText(field('Phone number'), '019-8765432');
      await tapButton(tester, 'Save Changes');

      final sent = jsonDecode(server.last('PATCH', '/api/users/me')!.body);
      expect(sent, {'name': 'New Name', 'phone': '019-8765432'});
      expect(find.text('Edit Account Details'), findsNothing);
      expect(find.text('New Name'), findsOneWidget);
      expect(find.text('Account details updated.'), findsOneWidget);
      expect(jsonDecode(storage.userJson!)['name'], 'New Name');
    });

    testWidgets('the banner can be dismissed', (tester) async {
      await openProfile(tester, FakeServer());
      await tester.tap(find.byTooltip('Edit account details'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Phone number'), '019-8765432');
      await tapButton(tester, 'Save Changes');

      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pumpAndSettle();
      expect(find.text('Account details updated.'), findsNothing);
    });

    testWidgets('the banner goes when leaving My Profile', (tester) async {
      await openProfile(tester, FakeServer());
      await tester.tap(find.byTooltip('Edit account details'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Phone number'), '019-8765432');
      await tapButton(tester, 'Save Changes');
      expect(find.text('Account details updated.'), findsOneWidget);

      // Back to the tabs, then open it again.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ProfileChip));
      await tester.pumpAndSettle();
      expect(find.text('Account details updated.'), findsNothing);

      // Opening a page from My Profile clears it too.
      await tester.tap(find.byTooltip('Edit account details'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Phone number'), '012-3456789');
      await tapButton(tester, 'Save Changes');
      expect(find.text('Account details updated.'), findsOneWidget);
      await tester.tap(find.byTooltip('Edit account details'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Account details updated.'), findsNothing);
    });

    testWidgets('Save Changes is off until something changes', (tester) async {
      final server = FakeServer();
      await openProfile(tester, server);
      await tester.tap(find.byTooltip('Edit account details'));
      await tester.pumpAndSettle();

      final save = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Save Changes'),
      );
      expect(save.onPressed, isNull);

      await tester.enterText(field('Phone number'), '019-8765432');
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Save Changes'),
            )
            .onPressed,
        isNotNull,
      );

      // Changing it back means nothing to save again.
      await tester.enterText(field('Phone number'), '012-3456789');
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Save Changes'),
            )
            .onPressed,
        isNull,
      );
      expect(server.last('PATCH', '/api/users/me'), isNull);
    });

    testWidgets('leaving with unsaved changes asks first', (tester) async {
      final server = FakeServer();
      await openProfile(tester, server);
      await tester.tap(find.byTooltip('Edit account details'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Full name'), 'Other Name');

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Discard Changes?'), findsOneWidget);
      expectDiscardIsRed(tester);
      await tapButton(tester, 'Keep Editing');
      expect(find.text('Edit Account Details'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tapButton(tester, 'Discard');
      expect(find.text('Edit Account Details'), findsNothing);
      expect(server.last('PATCH', '/api/users/me'), isNull);
    });

    testWidgets('invalid input saves nothing', (tester) async {
      final server = FakeServer();
      await openProfile(tester, server);
      await tester.tap(find.byTooltip('Edit account details'));
      await tester.pumpAndSettle();

      await tester.enterText(field('Full name'), ' ');
      await tester.enterText(field('Phone number'), 'abc');
      await tapButton(tester, 'Save Changes');

      expect(find.text('Enter your full name.'), findsOneWidget);
      expect(find.text('Enter a valid phone number.'), findsOneWidget);
      expect(server.last('PATCH', '/api/users/me'), isNull);
    });

    testWidgets('an added pic gets a green ring', (tester) async {
      final server = FakeServer()
        ..photo = {'photoUrl': 'https://example.com/framed.jpg'};
      await openProfile(tester, server);

      expect(
        find.ancestor(
          of: find.byType(CircleAvatar),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Container &&
                (w.decoration as BoxDecoration?)?.shape == BoxShape.circle,
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('leaving without changes shows no banner', (tester) async {
      final server = FakeServer();
      await openProfile(tester, server);
      await tester.tap(find.byTooltip('Edit account details'));
      await tester.pumpAndSettle();
      final page = tester.widget<EditDetailsPage>(find.byType(EditDetailsPage));
      expect(page.photoPicker, isNull);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Dismiss'), findsNothing);
    });
  });

  group('AC2 edit profile picture', () {
    Future<Result<Object?>> openPicture(
      WidgetTester tester,
      FakeServer server, {
      PhotoPicker? picker,
    }) => pumpAloneForResult(
      tester,
      server,
      EditPicturePage(
        profile: UserProfile.fromJson(server.profile),
        photoPicker:
            picker ??
            FakePhotoPicker(
              const PickedPhoto(bytes: [1, 2, 3], filename: 'me.jpg'),
            ),
        sizer: fakeSize,
      ),
    );

    FilledButton confirm(WidgetTester tester) => tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Confirm'),
    );

    testWidgets('nothing to confirm or undo until something changes', (
      tester,
    ) async {
      await openPicture(tester, FakeServer());

      expect(find.text('No profile picture'), findsOneWidget);
      expect(confirm(tester).onPressed, isNull);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Undo'))
            .onPressed,
        isNull,
      );
    });

    testWidgets('a new picture is previewed and only saved on Confirm', (
      tester,
    ) async {
      final server = FakeServer();
      final picker = FakePhotoPicker(
        const PickedPhoto(bytes: [1, 2, 3], filename: 'me.jpg'),
      );
      final closed = await openPicture(tester, server, picker: picker);

      await tapButton(tester, 'Choose from Gallery');

      expect(picker.source, PhotoSource.gallery);
      expect(find.byType(PictureFramer), findsOneWidget);
      expect(find.byType(FramedImage), findsOneWidget);
      expect(find.text('Preview'), findsOneWidget);
      expect(server.last('PUT', '/api/users/me/photo'), isNull);

      await tapButton(tester, 'Confirm');

      final upload = server.last('PUT', '/api/users/me/photo')!;
      expect(upload.headers['content-type'], startsWith('multipart/form-data'));
      // A 1000 x 800 picture starts centred: the middle 800 x 800.
      expect(
        utf8.decode(upload.bodyBytes, allowMalformed: true),
        allOf(
          contains('filename="me.jpg"'),
          contains('name="cropX"\r\n\r\n0.1'),
          contains('name="cropWidth"\r\n\r\n0.8'),
        ),
      );
      expect(closed.value, isA<UserProfile>());
      expect(find.text('Edit Profile Picture'), findsNothing);
    });

    testWidgets('Undo puts back how it was when the page opened', (
      tester,
    ) async {
      await openPicture(tester, FakeServer());

      await tapButton(tester, 'Take a Photo');
      expect(find.byType(FramedImage), findsOneWidget);
      await tapButton(tester, 'Undo');

      expect(find.text('No profile picture'), findsOneWidget);
      expect(confirm(tester).onPressed, isNull);
    });

    testWidgets('the saved picture can be removed, or the removal undone', (
      tester,
    ) async {
      final server = FakeServer()..photo = savedPhoto;
      await openPicture(tester, server);

      await tapButton(tester, 'Remove Picture');
      expect(find.text('No profile picture'), findsOneWidget);
      await tapButton(tester, 'Undo');
      expect(find.byType(PictureFramer), findsOneWidget);
      expect(confirm(tester).onPressed, isNull);

      await tapButton(tester, 'Remove Picture');
      await tapButton(tester, 'Confirm');
      expect(server.last('DELETE', '/api/users/me/photo'), isNotNull);
    });

    testWidgets('the saved picture is framed again without a new upload', (
      tester,
    ) async {
      final server = FakeServer()..photo = savedPhoto;
      await openPicture(tester, server);
      expect(confirm(tester).onPressed, isNull);

      await tester.drag(find.byType(Slider), const Offset(200, 0));
      await tester.pumpAndSettle();
      await tapButton(tester, 'Confirm');

      final sent = jsonDecode(
        server.last('PATCH', '/api/users/me/photo')!.body,
      );
      expect(sent['crop']['width'], lessThan(0.8));
      expect(server.last('PUT', '/api/users/me/photo'), isNull);
    });

    testWidgets('an older picture without its original cannot be moved', (
      tester,
    ) async {
      final server = FakeServer()
        ..photo = {'photoUrl': 'https://example.com/framed.jpg'};
      await openPicture(tester, server);

      expect(
        find.text('Choose a new picture to change the framing.'),
        findsOneWidget,
      );
      expect(find.byType(Slider), findsNothing);
    });

    testWidgets('a failed upload shows the message and stays open', (
      tester,
    ) async {
      final server = FakeServer()..photoUploads = false;
      await openPicture(tester, server);

      await tapButton(tester, 'Choose from Gallery');
      await tapButton(tester, 'Confirm');

      expect(find.text('Not found'), findsOneWidget);
      expect(find.text('Edit Profile Picture'), findsOneWidget);
    });

    testWidgets('leaving with a new picture asks first', (tester) async {
      final server = FakeServer();
      await openPicture(tester, server);
      await tapButton(tester, 'Choose from Gallery');

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Discard Changes?'), findsOneWidget);
      expectDiscardIsRed(tester);
      await tapButton(tester, 'Discard');
      expect(find.text('open'), findsOneWidget);
      expect(server.last('PUT', '/api/users/me/photo'), isNull);
    });

    testWidgets('a confirmed picture shows on Edit Account Details', (
      tester,
    ) async {
      final server = FakeServer();
      final closed = await pumpAloneForResult(
        tester,
        server,
        EditDetailsPage(
          photoPicker: FakePhotoPicker(
            const PickedPhoto(bytes: [1, 2, 3], filename: 'me.jpg'),
          ),
          sizer: fakeSize,
        ),
      );

      await tapButton(tester, 'Edit Profile Picture');
      await tapButton(tester, 'Choose from Gallery');
      await tapButton(tester, 'Confirm');

      // Back on Edit Account Details, with no "Not saved yet" note.
      expect(find.text('Edit Account Details'), findsOneWidget);
      expect(find.text('Not saved yet'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      final change = closed.value as ProfileChange;
      expect(change.message, 'Profile picture updated.');
      expect(change.profile?.photoUrl, 'https://example.com/framed.jpg');
    });
  });

  group('AC3 change email', () {
    testWidgets('sends a code, then the code changes the email', (
      tester,
    ) async {
      final server = FakeServer();
      final storage = await openProfile(tester, server);

      await tester.tap(find.byTooltip('Edit account details'));
      await tester.pumpAndSettle();
      expect(field('Current password'), findsNothing);
      await tester.enterText(field('Email'), 'New@Example.com');
      await tester.pumpAndSettle();
      await tester.enterText(field('Current password'), 'oldpass123');
      await tapButton(tester, 'Save and Send Code');

      expect(jsonDecode(server.last('POST', '/api/users/me/email')!.body), {
        'newEmail': 'new@example.com',
        'currentPassword': 'oldpass123',
      });
      expect(
        find.textContaining('Code sent to new@example.com'),
        findsOneWidget,
      );

      await tester.enterText(find.byType(TextField).last, '123456');
      await tapButton(tester, 'Verify');

      expect(find.text(breakableEmail('new@example.com')), findsOneWidget);
      expect(
        find.text(
          'Account details updated. Your email is now new@example.com.',
        ),
        findsOneWidget,
      );
      expect(jsonDecode(storage.userJson!)['email'], 'new@example.com');
    });

    testWidgets('editing the email explains the change and can be undone', (
      tester,
    ) async {
      await openProfile(tester, FakeServer());
      await tester.tap(find.byTooltip('Edit account details'));
      await tester.pumpAndSettle();

      await tester.enterText(field('Email'), 'new@example.com');
      await tester.pumpAndSettle();
      expect(
        find.textContaining("We'll email a code to the new address"),
        findsOneWidget,
      );

      await tapButton(tester, 'Keep Current Email');
      expect(find.text(breakableEmail('person@example.com')), findsOneWidget);
      expect(field('Current password'), findsNothing);
      expect(find.text('Save Changes'), findsOneWidget);
    });

    testWidgets('keeping the current email at the code step cancels it', (
      tester,
    ) async {
      final server = FakeServer();
      await openProfile(tester, server);
      await tester.tap(find.byTooltip('Edit account details'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Email'), 'new@example.com');
      await tester.pumpAndSettle();
      await tester.enterText(field('Current password'), 'oldpass123');
      await tapButton(tester, 'Save and Send Code');

      await tapButton(tester, 'Keep My Current Email');

      expect(server.last('DELETE', '/api/users/me/email'), isNotNull);
      expect(field('Email'), findsOneWidget);
      expect(find.text(breakableEmail('person@example.com')), findsOneWidget);
    });

    testWidgets('the code step stays in the email box with the fields locked', (
      tester,
    ) async {
      final server = FakeServer();
      await openProfile(tester, server);
      await tester.tap(find.byTooltip('Edit account details'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Email'), 'new@example.com');
      await tester.pumpAndSettle();
      await tester.enterText(field('Current password'), 'oldpass123');
      await tapButton(tester, 'Save and Send Code');

      // The fields above stay on screen, and the code is entered in the box.
      expect(field('Full name'), findsOneWidget);
      expect(find.text('Save Changes'), findsNothing);
      expect(find.text('Verify'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byType(IgnorePointer),
          matching: find.byType(Form),
        ),
        findsWidgets,
      );
      final locked = tester.widget<IgnorePointer>(
        find
            .ancestor(
              of: field('Full name'),
              matching: find.byType(IgnorePointer),
            )
            .first,
      );
      expect(locked.ignoring, isTrue);
    });

    testWidgets('the form waits for the profile so nothing jumps', (
      tester,
    ) async {
      await openProfile(tester, FakeServer());
      await tester.tap(find.byTooltip('Edit account details'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      // Fields only appear together, once the profile has loaded.
      expect(
        field('Full name').evaluate().isEmpty ==
            field('Email').evaluate().isEmpty,
        isTrue,
      );
    });

    testWidgets('a Google-linked account sees its email read-only', (
      tester,
    ) async {
      await openProfile(
        tester,
        FakeServer(hasPassword: false, isGoogleLinked: true),
      );
      await tester.tap(find.byTooltip('Edit account details'));
      await tester.pumpAndSettle();

      expect(field('Email'), findsNothing);
      expect(
        find.text("Linked to Google, so it can't be changed here."),
        findsOneWidget,
      );
    });

    testWidgets(
      'with the server down, the email shows in its box but cannot be edited',
      (tester) async {
        final server = FakeServer();
        await openProfile(tester, server);
        server.profileDown = true;
        await tester.tap(find.byTooltip('Edit account details'));
        await tester.pumpAndSettle();

        // Shown as text, not a field, and wraps after "@" or a dot instead
        // of being cut off.
        final readOnly = find.byKey(const ValueKey('email-read-only'));
        expect(readOnly, findsOneWidget);
        expect(field('Email'), findsNothing);
        final shown = tester
            .widgetList<Text>(
              find.descendant(of: readOnly, matching: find.byType(Text)),
            )
            .map((text) => text.data?.replaceAll('\u200B', ''));
        expect(shown, contains('person@example.com'));
        expect(find.text(EditDetailsPage.emailOfflineNote), findsOneWidget);
        // Says what failed and why, with Try Again.
        final failed = find.byKey(const ValueKey('edit-details-load-error'));
        expect(failed, findsOneWidget);
        expect(
          find.descendant(
            of: failed,
            matching: find.textContaining("Couldn't load your saved details"),
          ),
          findsOneWidget,
        );
        server.profileDown = false;
        await tester.tap(
          find.descendant(of: failed, matching: find.text('Try Again')),
        );
        await tester.pumpAndSettle();
        expect(failed, findsNothing);
        expect(tester.widget<TextFormField>(field('Email')).enabled, isTrue);
        expect(
          tester.widget<TextFormField>(field('Full name')).enabled,
          isTrue,
        );
      },
    );
  });

  group('AC4 change password', () {
    testWidgets('a wrong current password shows an error and stays logged in', (
      tester,
    ) async {
      final storage = await openProfile(tester, FakeServer());

      await tapButton(tester, 'Change Password');
      expect(
        find.text('Changing it logs you out on your other devices.'),
        findsOneWidget,
      );
      // The page fades under its title bar, like the header.
      expect(
        find.ancestor(
          of: field('Current password'),
          matching: find.byType(ScrollEdgeFade),
        ),
        findsOneWidget,
      );
      await tester.enterText(field('Current password'), 'wrongpass1');
      await tester.enterText(field('New password'), 'newpass456');
      await tester.enterText(field('Confirm password'), 'newpass456');
      await tapButton(tester, 'Change Password');

      expect(find.text('Your current password is incorrect.'), findsOneWidget);
      expect(storage.token, 'saved');
    });

    testWidgets('success keeps this phone logged in with the new token', (
      tester,
    ) async {
      final storage = await openProfile(tester, FakeServer());

      await tapButton(tester, 'Change Password');
      await tester.enterText(field('Current password'), 'oldpass123');
      await tester.enterText(field('New password'), 'newpass456');
      await tester.enterText(field('Confirm password'), 'newpass456');
      await tapButton(tester, 'Change Password');

      expect(storage.token, 'new-token');
      expect(
        find.text(
          'Password changed. All other active sessions have been logged out.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the same password or a mismatch is caught before sending', (
      tester,
    ) async {
      final server = FakeServer();
      await openProfile(tester, server);

      await tapButton(tester, 'Change Password');
      await tester.enterText(field('Current password'), 'oldpass123');
      await tester.enterText(field('New password'), 'oldpass123');
      await tester.enterText(field('Confirm password'), 'different1');
      await tapButton(tester, 'Change Password');

      expect(
        find.text('Choose a password different from your current one.'),
        findsOneWidget,
      );
      expect(find.text('Passwords do not match.'), findsOneWidget);
      expect(server.last('POST', '/api/users/me/password'), isNull);
    });
  });

  group('AC5 business edit', () {
    final initial = VendorProfile.fromJson(vendorJson);

    testWidgets(
      'moving the pin warns about listings, then saves and clears the place ID',
      (tester) async {
        final server = FakeServer(role: 'vendor')
          ..summary = {
            'listingCount': 3,
            'activeListingCount': 0,
            'activeOrderCount': 0,
          };
        final page = Builder(
          builder: (context) => VendorSetupPage(
            initial: initial,
            mapBuilder: fakeMap,
            locationService: NoLocation(),
            confirmLocationChange: confirmLocationChange,
          ),
        );
        await pumpAlone(tester, server, page);

        expect(find.text('Stall Details'), findsOneWidget);
        await tester.tap(find.text('map'));
        await tester.pumpAndSettle();
        await tapButton(tester, 'Save Changes');

        expect(
          find.text(
            'This changes the pickup location on all 3 of your listings.',
          ),
          findsOneWidget,
        );
        await tapButton(tester, 'Change Location');

        final sent = jsonDecode(server.last('PUT', '/api/vendors/me')!.body);
        expect(sent['location'], {
          'type': 'Point',
          'coordinates': [103.64, 1.56],
        });
        expect(sent.containsKey('placeId'), isFalse);
        expect(find.text('Stall Details'), findsNothing);
      },
    );

    testWidgets('Save Changes is off until something changes', (tester) async {
      await pumpAlone(
        tester,
        FakeServer(role: 'vendor'),
        VendorSetupPage(
          initial: initial,
          mapBuilder: fakeMap,
          locationService: NoLocation(),
          confirmLocationChange: confirmLocationChange,
        ),
      );
      FilledButton save() => tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Save Changes'),
      );

      expect(save().onPressed, isNull);
      await tester.enterText(field('Description (optional)'), 'New text');
      await tester.pump();
      expect(save().onPressed, isNotNull);
    });

    testWidgets('Save Changes is busy while the listings are checked', (
      tester,
    ) async {
      final gate = Completer<void>();
      final server = FakeServer(role: 'vendor')
        ..summary = {
          'listingCount': 2,
          'activeListingCount': 0,
          'activeOrderCount': 0,
        }
        ..summaryGate = gate;
      await pumpAlone(
        tester,
        server,
        VendorSetupPage(
          initial: initial,
          mapBuilder: fakeMap,
          locationService: NoLocation(),
          confirmLocationChange: confirmLocationChange,
        ),
      );
      await tester.tap(find.text('map'));
      await tester.pumpAndSettle();
      final save = find.widgetWithText(FilledButton, 'Save Changes');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pump();

      expect(save, findsNothing);
      final busy = find.ancestor(
        of: find.byType(CircularProgressIndicator),
        matching: find.byType(FilledButton),
      );
      expect(tester.widget<FilledButton>(busy).onPressed, isNull);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Change Pickup Location?'), findsOneWidget);
      await tapButton(tester, 'Cancel');
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
    });

    testWidgets('cancelling the warning saves nothing', (tester) async {
      final server = FakeServer(role: 'vendor')
        ..summary = {
          'listingCount': 2,
          'activeListingCount': 0,
          'activeOrderCount': 0,
        };
      await pumpAlone(
        tester,
        server,
        VendorSetupPage(
          initial: initial,
          mapBuilder: fakeMap,
          locationService: NoLocation(),
          confirmLocationChange: confirmLocationChange,
        ),
      );

      await tester.enterText(field('Pickup address'), 'Arked Meranti');
      expect(tester.testTextInput.isVisible, isTrue);
      await tapButton(tester, 'Save Changes');
      await tapButton(tester, 'Cancel');

      expect(server.last('PUT', '/api/vendors/me'), isNull);
      // Closing the question doesn't bring the keyboard back.
      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('leaving with a moved pin asks first', (tester) async {
      final server = FakeServer(role: 'vendor');
      final result = await pumpAloneForResult(
        tester,
        server,
        VendorSetupPage(
          initial: initial,
          mapBuilder: fakeMap,
          locationService: NoLocation(),
          confirmLocationChange: confirmLocationChange,
        ),
      );

      // Nothing changed yet: back leaves straight away.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Stall Details'), findsNothing);

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('map'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Discard Changes?'), findsOneWidget);
      expectDiscardIsRed(tester);
      await tapButton(tester, 'Keep Editing');
      expect(find.text('Stall Details'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tapButton(tester, 'Discard');
      expect(find.text('Stall Details'), findsNothing);
      expect(result.value, isNull);
      expect(server.last('PUT', '/api/vendors/me'), isNull);
    });

    testWidgets('Use my current location hides the keyboard', (tester) async {
      await pumpAlone(
        tester,
        FakeServer(role: 'vendor'),
        VendorSetupPage(
          initial: initial,
          mapBuilder: fakeMap,
          locationService: HereLocation(),
          confirmLocationChange: confirmLocationChange,
        ),
      );
      await tester.showKeyboard(field('Stall name'));
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.tap(find.text('Use My Current Location'));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);
      expect(find.text('Pin placed. Tap the map to move it.'), findsOneWidget);
    });

    testWidgets(
      'changing only the name skips the warning and keeps the place ID',
      (tester) async {
        final server = FakeServer(role: 'vendor');
        await pumpAlone(
          tester,
          server,
          VendorSetupPage(
            initial: initial,
            mapBuilder: fakeMap,
            locationService: NoLocation(),
            confirmLocationChange: confirmLocationChange,
          ),
        );

        await tester.enterText(field('Stall name'), 'Warung Baru');
        await tapButton(tester, 'Save Changes');

        expect(server.last('GET', '/api/users/me/summary'), isNull);
        final sent = jsonDecode(server.last('PUT', '/api/vendors/me')!.body);
        expect(sent['stallName'], 'Warung Baru');
        expect(sent['placeId'], 'place-1');
      },
    );
  });

  group('AC6 delete account', () {
    testWidgets('active orders block deletion with an explanation', (
      tester,
    ) async {
      final server = FakeServer()
        ..summary = {
          'listingCount': 0,
          'activeListingCount': 0,
          'activeOrderCount': 2,
        };
      await openProfile(tester, server);

      await openDeleteAccount(tester);

      expect(find.text("You Can't Delete Your Account Yet"), findsOneWidget);
      // A customer is told only about their orders, never listings.
      expect(find.textContaining('2 orders still to collect'), findsOneWidget);
      expect(find.textContaining('listing'), findsNothing);
      expect(server.last('DELETE', '/api/users/me'), isNull);
    });

    testWidgets(
      'a vendor is warned about their listings, confirms with a password and is logged out',
      (tester) async {
        final server = FakeServer(role: 'vendor')
          ..summary = {
            'listingCount': 4,
            'activeListingCount': 0,
            'activeOrderCount': 0,
          };
        final storage = await openProfile(tester, server);

        await openDeleteAccount(tester);
        expect(find.text('Your 4 listings'), findsOneWidget);
        expect(find.text('Your stall details'), findsOneWidget);
        expect(find.text('Your cart'), findsNothing);
        expect(
          find.textContaining('permanent', findRichText: true),
          findsOneWidget,
        );
        await tapButton(tester, 'Continue');

        expect(find.text('Are You Sure?'), findsOneWidget);
        final mark = find.byKey(const ValueKey('delete-account-mark'));
        if (mark.evaluate().isNotEmpty) {
          expect(
            tester.getTopLeft(find.text('Are You Sure?')).dy -
                tester.getBottomLeft(mark).dy,
            closeTo(24, 0.5),
          );
        }
        await tapButton(tester, 'Yes, Delete Permanently');

        await tester.enterText(field('Password'), 'wrongpass1');
        await tapButton(tester, 'Delete Permanently');
        expect(
          find.text('Your password is incorrect. 2 tries left.'),
          findsOneWidget,
        );
        expect(storage.token, 'saved');

        await tester.enterText(field('Password'), 'secret123');
        await tapButton(tester, 'Delete Permanently');

        expect(jsonDecode(server.last('DELETE', '/api/users/me')!.body), {
          'password': 'secret123',
        });
        expect(find.byType(LoginPage), findsOneWidget);
        expect(find.text(accountDeletedMessage), findsOneWidget);
        expect(storage.token, isNull);
      },
    );

    testWidgets('an account with Google and a password is told which one', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final hint = find.byKey(const ValueKey('delete-account-google-hint'));
      await openProfile(tester, FakeServer(isGoogleLinked: true));
      await openDeleteAccount(tester);
      await tapButton(tester, 'Continue');
      await tapButton(tester, 'Yes, Delete Permanently');
      expect(hint, findsOneWidget);
      expect(field('Password'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final (size, scale) in [
      (const Size(320, 568), 1.0),
      (const Size(320, 568), 2.0),
      (const Size(360, 640), 1.3),
      (const Size(360, 800), 2.0),
      (const Size(411, 914), 1.0),
    ]) {
      testWidgets('the last delete step fits above the keyboard at '
          '${size.width.toInt()}x${size.height.toInt()} x$scale', (
        tester,
      ) async {
        await loadRoboto();
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(411, 914);
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await openProfile(tester, FakeServer(isGoogleLinked: true));
        await openDeleteAccount(tester);
        await tapButton(tester, 'Continue');
        await tapButton(tester, 'Yes, Delete Permanently');
        tester.view.physicalSize = size;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await tester.pumpAndSettle();
        void expectShown(Finder shown) {
          final room = tester.getRect(
            find
                .descendant(
                  of: find.byType(AlertDialog),
                  matching: find.byType(SingleChildScrollView),
                )
                .first,
          );
          final box = tester.getRect(shown);
          expect(box.top, greaterThanOrEqualTo(room.top - 1));
          expect(box.bottom, lessThanOrEqualTo(room.bottom + 1));
        }

        expectShown(find.byKey(const ValueKey('delete-account-google-hint')));
        await tester.ensureVisible(field('Password'));
        await tester.tap(field('Password'));
        tester.view.viewInsets = FakeViewPadding(bottom: size.height * 0.4);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expectShown(field('Password'));

        await tester.enterText(field('Password'), 'wrongpass1');
        await tapButton(tester, 'Delete Permanently');
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expectShown(find.text('Your password is incorrect. 2 tries left.'));
      });
    }

    for (final (name, server) in [
      ('only a password', () => FakeServer()),
      (
        'only Google',
        () => FakeServer(hasPassword: false, isGoogleLinked: true),
      ),
    ]) {
      testWidgets('an account with $name gets no password hint', (
        tester,
      ) async {
        await openProfile(tester, server());
        await openDeleteAccount(tester);
        await tapButton(tester, 'Continue');
        await tapButton(tester, 'Yes, Delete Permanently');
        expect(find.text('Confirm Deletion'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('delete-account-google-hint')),
          findsNothing,
        );
      });
    }

    testWidgets('a Google-only account types DELETE', (tester) async {
      final server = FakeServer(hasPassword: false, isGoogleLinked: true);
      await openProfile(tester, server);

      await openDeleteAccount(tester);
      await tapButton(tester, 'Continue');
      await tapButton(tester, 'Yes, Delete Permanently');
      await tester.enterText(field('Type DELETE'), 'delete');
      await tapButton(tester, 'Delete Permanently');
      expect(find.text('Type DELETE to confirm.'), findsOneWidget);
      expect(server.last('DELETE', '/api/users/me'), isNull);

      await tester.enterText(field('Type DELETE'), 'DELETE');
      await tapButton(tester, 'Delete Permanently');
      expect(jsonDecode(server.last('DELETE', '/api/users/me')!.body), {
        'confirm': 'DELETE',
      });
      expect(find.byType(LoginPage), findsOneWidget);
    });
  });

  group('AC6 delete account, more', () {
    testWidgets('deleting on a phone with notifications does not say the '
        'session ended', (tester) async {
      final server = FakeServer();
      final storage = await openProfile(
        tester,
        server,
        push: const _RegisteredPush(),
      );

      await openDeleteAccount(tester);
      await tapButton(tester, 'Continue');
      await tapButton(tester, 'Yes, Delete Permanently');
      await tester.enterText(field('Password'), 'secret123');
      await tapButton(tester, 'Delete Permanently');

      expect(server.last('DELETE', '/api/notifications/devices'), isNotNull);
      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.text(accountDeletedMessage), findsOneWidget);
      expect(find.text(AuthProvider.sessionEndedMessage), findsNothing);
      expect(storage.token, isNull);
    });

    testWidgets('keeping the account at the second question stops', (
      tester,
    ) async {
      final server = FakeServer();
      await openProfile(tester, server);

      await openDeleteAccount(tester);
      await tapButton(tester, 'Continue');
      await tapButton(tester, 'Keep My Account');

      expect(field('Password'), findsNothing);
      expect(server.last('DELETE', '/api/users/me'), isNull);
    });

    testWidgets('too many wrong tries shows the wait', (tester) async {
      final storage = await openProfile(tester, FakeServer());

      await openDeleteAccount(tester);
      await tapButton(tester, 'Continue');
      await tapButton(tester, 'Yes, Delete Permanently');
      await tester.enterText(field('Password'), 'lockedout1');
      await tapButton(tester, 'Delete Permanently');

      expect(
        find.text('Too many wrong tries. Try again in 15 minutes.'),
        findsOneWidget,
      );
      expect(storage.token, 'saved');
    });
  });

  group('lockout', () {
    String inMinutes(int minutes) =>
        DateTime.now().add(Duration(minutes: minutes)).toIso8601String();

    testWidgets('greys out Change password and says why', (tester) async {
      final server = FakeServer()..lockedUntil = inMinutes(10);
      await openProfile(tester, server);

      final button = tester.widget<TextButton>(
        find.widgetWithText(TextButton, 'Change Password'),
      );
      expect(button.onPressed, isNull);
      expect(
        find.text('Locked for 10 minutes after too many wrong password tries.'),
        findsOneWidget,
      );
    });

    testWidgets('deletion says it is locked straight away', (tester) async {
      final server = FakeServer()..lockedUntil = inMinutes(3);
      await openProfile(tester, server);

      await openDeleteAccount(tester);

      expect(find.text('Too Many Wrong Tries'), findsOneWidget);
      expect(find.textContaining('Account deletion is locked'), findsOneWidget);
      expect(server.last('GET', '/api/users/me/summary'), isNull);
    });

    testWidgets('a lock during an email change keeps the box in place', (
      tester,
    ) async {
      final server = FakeServer();
      await openProfile(tester, server);
      await tester.tap(find.byTooltip('Edit account details'));
      await tester.pumpAndSettle();
      await tester.enterText(field('Email'), 'new@example.com');
      await tester.pumpAndSettle();
      await tester.enterText(field('Current password'), 'lockedout1');
      final before = tester.getTopLeft(field('Current password'));
      await tapButton(tester, 'Save and Send Code');

      // Same fields, same place; the box now explains the lock.
      expect(field('Email'), findsOneWidget);
      expect(field('Current password'), findsOneWidget);
      expect(tester.getTopLeft(field('Current password')), before);
      expect(
        find.textContaining('Email changes are locked for 15 minutes'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Save and Send Code'),
            )
            .onPressed,
        isNull,
      );

      // Keeping the current email lets other changes be saved.
      await tapButton(tester, 'Keep Current Email');
      expect(field('Email'), findsNothing);
      expect(find.textContaining('Email changes are locked'), findsOneWidget);
    });

    testWidgets('the email field becomes read-only', (tester) async {
      final server = FakeServer()..lockedUntil = inMinutes(1);
      await openProfile(tester, server);
      await tester.tap(find.byTooltip('Edit account details'));
      await tester.pumpAndSettle();

      expect(field('Email'), findsNothing);
      expect(
        find.textContaining('Email changes are locked for 1 minute'),
        findsOneWidget,
      );
    });
  });

  testWidgets('the avatar shows the green ring and a spinner while loading', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ProfileAvatar(name: 'Test Person', isLoading: true),
      ),
    );
    expect(find.text('TP'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Container &&
            (w.decoration as BoxDecoration?)?.color == AppColors.primary,
      ),
      findsOneWidget,
    );
  });

  group('pic framing maths', () {
    const image = Size(1000, 500);

    test('starts centred, just covering the circle', () {
      final frame = PicFrame.centred(image, 200);
      final crop = frame.toCrop();
      expect(crop.x, closeTo(0.25, 0.0001));
      expect(crop.y, 0);
      expect(crop.width, closeTo(0.5, 0.0001));
      expect(crop.height, closeTo(1, 0.0001));
    });

    test('cannot move past the picture edge', () {
      final frame = PicFrame.centred(image, 200).moveBy(const Offset(999, 0));
      expect(frame.toCrop().x, 0);
      final other = frame.moveBy(const Offset(-9999, 0));
      expect(other.toCrop().x, closeTo(0.5, 0.0001));
    });

    test('zoom stays between 1x and 4x', () {
      final frame = PicFrame.centred(image, 200);
      expect(frame.zoomAround(0.2, const Offset(100, 100)).zoom, 1);
      expect(frame.zoomAround(10, const Offset(100, 100)).zoom, 4);
    });

    test('a saved crop opens where it was left', () {
      const crop = PhotoCrop(x: 0.3, y: 0.2, width: 0.25, height: 0.5);
      final again = PicFrame.fromCrop(crop, image, 300).toCrop();
      expect(again.sameAs(crop), isTrue);
    });
  });

  test('the blocked message matches the server wording', () {
    const summary = AccountSummary(
      listingCount: 3,
      activeListingCount: 1,
      activeOrderCount: 2,
    );
    expect(summary.blocksDeletion, isTrue);
    expect(
      summary.blockedMessage,
      'You have 1 active listing and 2 active orders. You can delete your '
      'account once pickup has ended for all of them.',
    );
  });

  test('a vendor profile reads its pin as [lng, lat]', () {
    final profile = VendorProfile.fromJson(vendorJson);
    expect(profile.pin, const GeoPoint(1.559, 103.6385));
    expect(profile.placeId, 'place-1');
  });

  test('a verification notification opens only for a stall', () async {
    final platform = _TappedPush();
    addTearDown(platform.taps.close);
    final api = ApiClient(
      client: MockClient((_) async => jsonResponse({'count': 0})),
    );
    final controller = NotificationsController(
      platform: platform,
      repository: NotificationRepository(api),
      orders: OrderRepository(api),
    );
    addTearDown(controller.dispose);
    const verified = PushMessage(data: {'type': 'verification'});

    await controller.signedIn('customer');
    platform.taps.add(verified);
    await pumpEventQueue();
    expect(controller.takePendingLink(), isNull);

    await controller.beforeSignOut();
    await controller.signedIn('vendor');
    platform.taps.add(verified);
    await pumpEventQueue();
    expect(controller.takePendingLink()?.type, NotificationType.verification);
  });

  group('food preferences', () {
    Finder value(String key) => find.descendant(
      of: find.byKey(ValueKey('food-prefs-$key-value')),
      matching: find.byType(Text),
    );

    Future<void> openPage(WidgetTester tester) async {
      final edit = find.byTooltip('Edit food preferences');
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();
    }

    Finder saveButton() => find.descendant(
      of: find.byKey(const ValueKey('food-prefs-save')),
      matching: find.byType(FilledButton),
    );

    testWidgets('a customer sees their preferences, empty at first', (
      tester,
    ) async {
      await openProfile(tester, FakeServer());

      expect(find.text('Food Preferences'), findsOneWidget);
      expect(find.text('No'), findsOneWidget);
      expect(tester.widget<Text>(value('avoid').last).data, 'None');
      expect(find.text(foodPrefsNote), findsNothing);
    });

    testWidgets('a vendor has no food preferences', (tester) async {
      await openProfile(tester, FakeServer(role: 'vendor'));
      expect(find.text('Food Preferences'), findsNothing);
    });

    testWidgets('saved preferences show in list order', (tester) async {
      final server = FakeServer()
        ..foodPrefs = {
          'halalOnly': true,
          'avoid': ['peanut', 'egg', 'unknown'],
        };
      await openProfile(tester, server);

      expect(tester.widget<Text>(value('halal').last).data, 'Yes');
      expect(tester.widget<Text>(value('avoid').last).data, 'Egg, Peanut');
    });

    testWidgets('the pencil opens its own page, which saves the choices', (
      tester,
    ) async {
      final server = FakeServer();
      await openProfile(tester, server);
      await openPage(tester);

      expect(find.byType(FoodPrefsPage), findsOneWidget);
      expect(tester.widget<FilledButton>(saveButton()).onPressed, isNull);

      await tester.tap(find.byKey(const ValueKey('food-prefs-halal')));
      await tester.tap(find.byKey(const ValueKey('food-prefs-avoid-peanut')));
      await tester.tap(find.byKey(const ValueKey('food-prefs-avoid-egg')));
      await tester.pump();
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      final sent = server.last('PUT', '/api/users/me/food-preferences')!;
      expect(jsonDecode(sent.body), {
        'halalOnly': true,
        'avoid': ['egg', 'peanut'],
      });
      expect(find.byType(FoodPrefsPage), findsNothing);
      expect(find.text(FoodPrefsPage.doneMessage), findsOneWidget);
      expect(tester.widget<Text>(value('halal').last).data, 'Yes');
      expect(tester.widget<Text>(value('avoid').last).data, 'Egg, Peanut');
    });

    testWidgets('only the changed words animate, never the label or icon', (
      tester,
    ) async {
      await openProfile(tester, FakeServer());
      await openPage(tester);
      await tester.tap(find.byKey(const ValueKey('food-prefs-halal')));
      await tester.pump();
      await tester.tap(saveButton());

      Finder moving(Finder of) =>
          find.ancestor(of: of, matching: find.byType(SizeTransition));
      var folded = false;
      for (var i = 0; i < 40 && !folded; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (find.byType(FoodPrefsPage).evaluate().isNotEmpty) continue;
        folded = moving(find.text('Yes')).evaluate().isNotEmpty;
        if (folded) {
          expect(moving(find.text('Halal only')), findsNothing);
          expect(moving(find.byIcon(Icons.restaurant_outlined)), findsNothing);
        }
      }
      expect(folded, isTrue);
      await tester.pumpAndSettle();
      expect(find.text('No'), findsNothing);
    });

    testWidgets('the page says who sees them and links the Privacy Policy', (
      tester,
    ) async {
      final opened = <Uri>[];
      final original = openWebPage;
      openWebPage = (uri) async {
        opened.add(uri);
        return false;
      };
      addTearDown(() => openWebPage = original);
      await openProfile(tester, FakeServer());
      await openPage(tester);

      expect(find.text(foodPrefsNote), findsOneWidget);
      final link = find.byKey(const ValueKey('food-prefs-privacy'));
      expect(
        find.descendant(
          of: link,
          matching: find.text('Read Our Privacy Policy'),
        ),
        findsOneWidget,
      );
      // A full-size tap area, and the words no bigger than the note's.
      expect(tester.getSize(link).height, greaterThanOrEqualTo(48));
      // The words sit close under the note.
      expect(
        tester.getTopLeft(find.text('Read Our Privacy Policy')).dy -
            tester.getBottomLeft(find.text(foodPrefsNote)).dy,
        closeTo(8, 0.5),
      );
      // They line up with the note.
      final words = tester.getRect(find.text('Read Our Privacy Policy'));
      expect(
        words.left,
        closeTo(tester.getTopLeft(find.text(foodPrefsNote)).dx, 0.5),
      );
      // Pressed, the words lighten and nothing shows behind them.
      final label = find.text('Read Our Privacy Policy');
      double opacity() => tester
          .widget<Opacity>(
            find.ancestor(of: label, matching: find.byType(Opacity)).first,
          )
          .opacity;
      expect(opacity(), 1);
      final press = await tester.startGesture(tester.getCenter(label));
      await tester.pump(const Duration(milliseconds: 200));
      expect(opacity(), 0.55);
      await press.cancel();
      await tester.pumpAndSettle();
      // Read out on its own, without the notes above it.
      final handle = tester.ensureSemantics();
      final spoken = tester.getSemantics(link);
      expect(spoken.label, 'Read Our Privacy Policy');
      expect(spoken.rect.height, greaterThanOrEqualTo(48));
      handle.dispose();
      // The room below the words opens the link too.
      await tester.tapAt(
        tester.getRect(link).bottomCenter - const Offset(0, 2),
      );
      await tester.pump();
      expect(opened, [privacyUri]);
      expect(find.text(websiteFailed), findsOneWidget);
    });

    testWidgets('a failed save keeps the page open with the error', (
      tester,
    ) async {
      final server = FakeServer()..foodPrefsDown = true;
      await openProfile(tester, server);
      await openPage(tester);

      await tester.tap(find.byKey(const ValueKey('food-prefs-halal')));
      await tester.pump();
      await tester.tap(saveButton());
      await tester.pumpAndSettle();

      expect(find.byType(FoodPrefsPage), findsOneWidget);
      expect(find.text("Couldn't save. Try again."), findsOneWidget);
      expect(
        tester
            .widget<Switch>(find.byKey(const ValueKey('food-prefs-halal')))
            .value,
        isTrue,
      );
    });

    testWidgets('opened without preferences, the page loads them first', (
      tester,
    ) async {
      final server = FakeServer()
        ..foodPrefs = {
          'halalOnly': false,
          'avoid': ['milk'],
        };
      await pumpAlone(tester, server, const FoodPrefsPage());

      expect(
        tester
            .widget<FilterChip>(
              find.byKey(const ValueKey('food-prefs-avoid-milk')),
            )
            .selected,
        isTrue,
      );
      expect(tester.widget<FilledButton>(saveButton()).onPressed, isNull);
    });

    test('preferences from the server keep only known allergens', () {
      final prefs = FoodPrefs.fromJson({
        'halalOnly': true,
        'avoid': ['sesame', 'milk', 'pizza', 3],
      });
      expect(prefs.avoid, ['milk', 'sesame']);
      expect(prefs.avoidLabel, 'Milk, Sesame');
      expect(FoodPrefs.fromJson(null), FoodPrefs.none);
      expect(FoodPrefs.none.isEmpty, isTrue);
    });
  });

  group('a slow save closes only its own page', () {
    Future<void> check(
      WidgetTester tester,
      Widget page,
      Future<void> Function() fill,
      Finder save, {
      required bool leaves,
    }) async {
      final server = FakeServer();
      await pumpAloneForResult(tester, server, page);
      await fill();
      await tester.pump();
      final held = server.holdChanges = Completer<void>();
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pump();
      if (leaves) {
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('Discard Changes?'), findsNothing);
      }
      held.complete();
      await tester.pumpAndSettle();
      expect(find.text('open'), findsOneWidget);
      expect(find.byType(page.runtimeType), findsNothing);
      expect(tester.takeException(), isNull);
    }

    for (final leaves in [true, false]) {
      final when = leaves ? 'left while saving' : 'saved';

      testWidgets('Edit Account Details, $when', (tester) async {
        await check(
          tester,
          const EditDetailsPage(),
          () => tester.enterText(field('Full name'), 'Someone Else'),
          find.text('Save Changes'),
          leaves: leaves,
        );
      });

      testWidgets('Food Preferences, $when', (tester) async {
        await check(
          tester,
          const FoodPrefsPage(),
          () => tester.tap(find.byKey(const ValueKey('food-prefs-avoid-milk'))),
          find.byKey(const ValueKey('food-prefs-save')),
          leaves: leaves,
        );
      });

      testWidgets('Change Password, $when', (tester) async {
        await check(
          tester,
          const ChangePasswordPage(),
          () async {
            await tester.enterText(field('Current password'), 'oldpass123');
            await tester.enterText(field('New password'), 'password456');
            await tester.enterText(field('Confirm password'), 'password456');
          },
          find.widgetWithText(FilledButton, 'Change Password'),
          leaves: leaves,
        );
      });
    }
  });

  group('delete account lives on Edit Account Details', () {
    for (final role in ['customer', 'vendor']) {
      testWidgets('for a $role: not on My Profile, at the bottom of Edit', (
        tester,
      ) async {
        await openProfile(tester, FakeServer(role: role));
        expect(find.text('Delete Account'), findsNothing);

        await tester.tap(find.byTooltip('Edit account details'));
        await tester.pumpAndSettle();
        final button = find.byKey(
          const ValueKey('edit-details-delete-account'),
        );
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        expect(button, findsOneWidget);
        // Below the Save button, red outlined like the other delete actions.
        expect(
          tester.getTopLeft(button).dy,
          greaterThan(tester.getTopLeft(find.text('Save Changes')).dy),
        );
        final style = tester.widget<OutlinedButton>(button).style;
        expect(
          style?.foregroundColor?.resolve({}),
          Theme.of(tester.element(button)).colorScheme.error,
        );
      });
    }

    testWidgets('a blocked deletion still says why, in a note box', (
      tester,
    ) async {
      final server = FakeServer()
        ..summary = {
          'listingCount': 0,
          'activeListingCount': 0,
          'activeOrderCount': 1,
        };
      await openProfile(tester, server);
      await openDeleteAccount(tester);

      expect(find.text("You Can't Delete Your Account Yet"), findsOneWidget);
      expect(
        find.byKey(const ValueKey('delete-account-blocked')),
        findsOneWidget,
      );
    });
  });

  group('Location on My Profile', () {
    testWidgets('a customer sees Location Off and Turn On asks', (
      tester,
    ) async {
      final location = FakePositionSource(afterRequest: LocationAccess.allowed);
      await openProfile(tester, FakeServer(), positionSource: location);

      final row = find.byKey(const ValueKey('profile-location'));
      await tester.ensureVisible(row);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: row, matching: find.text('Off')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('profile-location-turn-on')));
      await tester.pumpAndSettle();

      expect(location.requests, 1);
      expect(find.byKey(const ValueKey('profile-location-on')), findsOneWidget);
    });

    testWidgets('denied for good, the button opens Settings', (tester) async {
      final location = FakePositionSource(access: LocationAccess.deniedForever);
      await openProfile(tester, FakeServer(), positionSource: location);

      final button = find.byKey(const ValueKey('profile-location-turn-on'));
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: button, matching: find.text('Open Settings')),
        findsOneWidget,
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(location.appSettingsOpened, 1);
      expect(location.requests, 0);
    });

    testWidgets('a vendor has no Location row', (tester) async {
      await openProfile(tester, FakeServer(role: 'vendor'));
      expect(find.byKey(const ValueKey('profile-location')), findsNothing);
    });
  });

  group('account pages fade, load and fit', () {
    testWidgets('a save refused for too many tries says so', (tester) async {
      final server = FakeServer()..saveLimited = true;
      await openProfile(tester, server);
      await openEditDetails(tester);
      await tester.enterText(field('Full name'), 'Customer One Updated');
      await tapButton(tester, 'Save Changes');
      expect(find.text('Too many tries. Try again later.'), findsOneWidget);
      expect(find.byType(EditDetailsPage), findsOneWidget);
    });

    test('framing never fails on rounding, at any frame and picture size', () {
      for (final frame in [80.0, 312.0, 552.0, 742.0]) {
        for (final image in const [
          Size(3, 7),
          Size(4032, 3024),
          Size(1080, 1081),
          Size(999, 1000),
        ]) {
          final start = PicFrame.centred(image, frame);
          expect(
            () => start.zoomAround(1.37, Offset(frame / 3, frame / 2)),
            returnsNormally,
          );
          expect(() => start.moveBy(const Offset(5, -5)), returnsNormally);
          final crop = start.toCrop();
          expect(
            () => PicFrame.fromCrop(crop, image, frame).moveBy(Offset.zero),
            returnsNormally,
          );
        }
      }
    });

    testWidgets('My Profile fades at its edges and shows Loading… for food '
        'preferences until they load', (tester) async {
      final server = FakeServer()
        ..foodPrefs = {
          'halalOnly': true,
          'avoid': ['gluten'],
        };
      final storage = FakeTokenStorage(
        token: 'saved',
        userJson: jsonEncode(server.user),
      );
      await startApp(tester, storage: storage, onRequest: server.handle);
      server.profileGate = Completer<void>();
      await tester.tap(find.byType(ProfileChip));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(
        find.ancestor(
          of: find.byType(ListView).first,
          matching: find.byType(ScrollEdgeFade),
        ),
        findsWidgets,
      );
      final halal = find.byKey(const ValueKey('food-prefs-halal-value'));
      await tester.ensureVisible(halal);
      await tester.pump();
      expect(
        find.descendant(of: halal, matching: find.text('Loading…')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: halal, matching: find.text('No')),
        findsNothing,
      );

      server.profileGate!.complete();
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: halal, matching: find.text('Yes')),
        findsOneWidget,
      );
    });

    testWidgets("food preferences that didn't load say so", (tester) async {
      final server = FakeServer()..profileDown = true;
      final storage = FakeTokenStorage(
        token: 'saved',
        userJson: jsonEncode(server.user),
      );
      await startApp(tester, storage: storage, onRequest: server.handle);
      await tester.tap(find.byType(ProfileChip));
      await tester.pumpAndSettle();
      for (final key in ['halal', 'avoid']) {
        final row = find.byKey(ValueKey('food-prefs-$key-value'));
        await tester.ensureVisible(row);
        expect(
          find.descendant(of: row, matching: find.text("Couldn't load")),
          findsOneWidget,
        );
      }
      expect(find.text('Loading…'), findsNothing);
    });

    for (final (width, scale) in const [
      (320.0, 1.0),
      (360.0, 1.5),
      (360.0, 2.0),
      (411.0, 2.0),
    ]) {
      void setSize(WidgetTester tester) {
        tester.view.physicalSize = Size(width, 640);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }

      testWidgets('Edit Account Details with the server down shows the page '
          'error and its Try Again at $width x$scale', (tester) async {
        final server = FakeServer();
        await openProfile(tester, server);
        setSize(tester);
        await tester.pumpAndSettle();
        server.profileDown = true;
        await openEditDetails(tester);
        expect(tester.takeException(), isNull);

        final failed = find.byKey(const ValueKey('edit-details-load-error'));
        expect(failed, findsOneWidget);
        final retry = find.descendant(
          of: failed,
          matching: find.byType(FilledButton),
        );
        expect(tester.getSize(retry).height, greaterThanOrEqualTo(48));
        expect(find.text("Couldn't load your saved details"), findsOneWidget);
        expect(find.text(EditDetailsPage.emailOfflineNote), findsOneWidget);
        expect(
          find.ancestor(
            of: find.byType(SingleChildScrollView).first,
            matching: find.byType(ScrollEdgeFade),
          ),
          findsWidgets,
        );

        server.profileDown = false;
        await tester.ensureVisible(retry);
        await tester.pumpAndSettle();
        await tester.tap(retry);
        await tester.pumpAndSettle();
        expect(failed, findsNothing);
      });

      testWidgets('Edit Profile Picture fits with every button reachable at '
          '$width x$scale', (tester) async {
        final server = FakeServer();
        await pumpAlone(
          tester,
          server,
          EditPicturePage(
            profile: UserProfile.fromJson(server.profile),
            photoPicker: FakePhotoPicker(
              const PickedPhoto(bytes: [1, 2, 3], filename: 'me.jpg'),
            ),
            sizer: fakeSize,
          ),
        );
        setSize(tester);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final label in ['Choose from Gallery', 'Take a Photo', 'Undo']) {
          final button = find.text(label);
          await tester.ensureVisible(button);
          await tester.pumpAndSettle();
          expect(tester.getRect(button).bottom, lessThanOrEqualTo(640));
          expect(button.hitTestable(), findsOneWidget);
        }
        expect(tester.takeException(), isNull);

        // With a picture to frame, the framer shares the room too.
        await tester.ensureVisible(find.text('Choose from Gallery'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Choose from Gallery'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(PictureFramer), findsOneWidget);
        // The crop area keeps a usable size, with its zoom slider.
        expect(
          tester.getSize(find.byType(PictureFramer)).height,
          greaterThanOrEqualTo(180),
        );
        expect(find.byType(Slider), findsOneWidget);
        final confirm = find.text('Confirm');
        await tester.ensureVisible(confirm);
        await tester.pumpAndSettle();
        expect(confirm.hitTestable(), findsOneWidget);
      });

      testWidgets('a chosen allergen shows a tick, and the Privacy Policy '
          'link is a full-size tap at $width x$scale', (tester) async {
        final server = FakeServer()
          ..foodPrefs = {
            'halalOnly': false,
            'avoid': ['milk'],
          };
        await pumpAlone(tester, server, const FoodPrefsPage());
        setSize(tester);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final scrollable = find
            .descendant(
              of: find.byKey(const ValueKey('food-prefs-page')),
              matching: find.byType(Scrollable),
            )
            .first;
        final milk = find.byKey(const ValueKey('food-prefs-avoid-milk'));
        await tester.scrollUntilVisible(milk, 100, scrollable: scrollable);
        expect(
          find.descendant(
            of: milk,
            matching: find.byKey(const ValueKey('allergen-tick')),
          ),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('allergen-tick')), findsOneWidget);
        final link = find.byKey(const ValueKey('food-prefs-privacy'));
        await tester.scrollUntilVisible(link, 100, scrollable: scrollable);
        expect(tester.getSize(link).height, greaterThanOrEqualTo(48));
        final note = tester.renderObject<RenderParagraph>(
          find.text(foodPrefsNote),
        );
        final words = tester.renderObject<RenderParagraph>(
          find.text('Read Our Privacy Policy'),
        );
        // Scaled once, like the note: not twice its size.
        expect(
          words.textScaler.scale(14),
          closeTo(note.textScaler.scale(14), 0.01),
        );
      });
    }
  });
}
