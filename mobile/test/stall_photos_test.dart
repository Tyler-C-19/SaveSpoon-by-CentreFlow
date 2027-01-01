import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:savespoon/core/network/api_client.dart';
import 'package:savespoon/core/theme/app_theme.dart';
import 'package:savespoon/core/widgets/load_error.dart';
import 'package:savespoon/features/listings/presentation/pages/frame_photo_page.dart';
import 'package:savespoon/features/profile/data/photo_picker.dart';
import 'package:savespoon/features/seller_profile/data/vendor_repository.dart';
import 'package:savespoon/features/seller_profile/domain/vendor_profile.dart';
import 'package:savespoon/features/seller_profile/presentation/pages/stall_photos_page.dart';

import 'helpers.dart';

class _Picker implements PhotoPicker {
  @override
  Future<PickedPhoto?> pick(PhotoSource source) async =>
      const PickedPhoto(bytes: [1, 2, 3], filename: 'stall.jpg');
}

// A wide 16:9 picture.
Future<Size?> _wide(BuildContext context, ImageProvider image) async =>
    const Size(1600, 900);

Map<String, dynamic> _photo(String id) => {
  'id': id,
  'url': 'https://cdn/full-$id.jpg',
  'thumbUrl': 'https://cdn/thumb-$id.jpg',
  'originalUrl': 'https://cdn/original-$id.jpg',
  'crop': {'x': 0, 'y': 0, 'width': 1, 'height': 1},
};

class _Server {
  _Server(List<String> ids) : photos = [for (final id in ids) _photo(id)];

  List<Map<String, dynamic>> photos;
  final List<String> calls = [];
  String? lastBody;
  http.Response? failWith;
  var added = 0;

  List<String> get changes => [
    for (final call in calls)
      if (!call.startsWith('GET')) call,
  ];

  Future<http.Response> handle(http.BaseRequest request) async {
    final path = request.url.path;
    calls.add('${request.method} $path');
    if (request is http.Request) lastBody = request.body;
    final fail = failWith;
    if (fail != null && request.method != 'GET') return fail;
    if (fail != null && request.method == 'GET' && calls.length == 1) {
      return fail;
    }
    final id = path.split('/').last;
    switch (request.method) {
      case 'POST':
        photos = [...photos, _photo('new${++added}')];
        return jsonResponse({'photos': photos}, 201);
      case 'PUT' when id == 'order':
        final ids = (jsonDecode(lastBody!)['ids'] as List).cast<String>();
        photos = [
          for (final want in ids) photos.firstWhere((p) => p['id'] == want),
        ];
      case 'PUT':
        // The server keeps the photo's id and place when replacing it.
        photos = [
          for (final photo in photos)
            photo['id'] == id
                ? {..._photo(id), 'url': 'https://cdn/replaced-$id.jpg'}
                : photo,
        ];
      case 'PATCH':
        break;
      case 'DELETE':
        photos = [
          for (final photo in photos)
            if (photo['id'] != id) photo,
        ];
    }
    return jsonResponse({'photos': photos});
  }
}

// MockClient only takes plain requests, so multipart ones are read first.
http.Client _client(_Server server) =>
    MockClient.streaming((request, body) async {
      final bytes = await body.toBytes();
      final copy = http.Request(request.method, request.url)
        ..headers.addAll(request.headers)
        ..bodyBytes = bytes;
      final response = await server.handle(copy);
      return http.StreamedResponse(
        Stream.value(response.bodyBytes),
        response.statusCode,
        headers: response.headers,
      );
    });

Future<List<Object?>> _pump(
  WidgetTester tester,
  _Server server, {
  Size size = const Size(800, 2400),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final results = <Object?>[];
  await tester.pumpWidget(
    Provider<VendorRepository>(
      create: (_) => VendorRepository(ApiClient(client: _client(server))),
      child: MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => results.add(
                await Navigator.of(context).push<Object?>(
                  MaterialPageRoute(
                    builder: (_) =>
                        StallPhotosPage(photoPicker: _Picker(), sizer: _wide),
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  return results;
}

Future<void> _pickAndConfirm(WidgetTester tester) async {
  await tester.tap(find.text('Take a Photo'));
  await tester.pumpAndSettle();
  expect(find.byType(FramePhotoPage), findsOneWidget);
  await tester.tap(find.text('Confirm'));
  await tester.pumpAndSettle();
}

Future<void> _addPhoto(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('stall-photo-add')));
  await tester.pumpAndSettle();
  await _pickAndConfirm(tester);
}

Future<void> _edit(WidgetTester tester, int slot, String action) async {
  await tester.tap(find.byKey(ValueKey('stall-photo-edit-$slot')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(action));
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('stall-photos-save')));
  await tester.pumpAndSettle();
}

FilledButton _saveButton(WidgetTester tester) => tester.widget<FilledButton>(
  find.descendant(
    of: find.byKey(const ValueKey('stall-photos-save')),
    matching: find.byType(FilledButton),
  ),
);

void main() {
  test('the vendor profile reads its stall photos', () {
    final profile = VendorProfile.fromJson({
      'stallName': 'Kafe Cendana',
      'location': {
        'coordinates': [103.6, 1.5],
      },
      'photos': [_photo('a')],
    });
    expect(profile.photos.single.id, 'a');
    expect(profile.photos.single.canReframe, isTrue);
  });

  testWidgets('the page shows saved photos, one place to add the next and a '
      'Save button that starts off', (tester) async {
    await _pump(tester, _Server(['a', 'b']));
    expect(find.widgetWithText(AppBar, 'Stall Photos'), findsOneWidget);
    expect(find.text('First Photo'), findsOneWidget);
    expect(find.byKey(const ValueKey('stall-photo-edit-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('stall-photo-edit-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('stall-photo-drag-1')), findsOneWidget);
    expect(find.text('Add Stall Photo'), findsOneWidget);
    expect(find.textContaining('2 of 3 added'), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNull);
    // Outlined, so it shows on a light green or white picture too.
    final edit = tester.widget<ButtonStyleButton>(
      find.byKey(const ValueKey('stall-photo-edit-0')),
    );
    final context = tester.element(
      find.byKey(const ValueKey('stall-photo-edit-0')),
    );
    expect(
      edit.style?.side?.resolve({})?.color,
      Theme.of(context).colorScheme.primary,
    );
  });

  testWidgets('a new photo is only uploaded on Save, which then closes the '
      'page', (tester) async {
    final server = _Server([]);
    final results = await _pump(tester, server);

    await _addPhoto(tester);
    expect(find.textContaining('Not saved'), findsOneWidget);
    expect(find.textContaining('1 of 3 added'), findsOneWidget);
    expect(server.changes, isEmpty);
    // Clear parts of the new picture show the light green customers see,
    // not the green border behind it.
    final backdrop = find.byKey(const ValueKey('photo-backdrop'));
    expect(backdrop, findsOneWidget);
    expect(
      tester.getRect(backdrop),
      tester
          .getRect(find.byKey(const ValueKey('stall-photo-preview')))
          .intersect(tester.getRect(backdrop)),
    );

    await _save(tester);
    expect(server.changes, ['POST /api/vendors/me/photos']);
    expect(server.lastBody, contains('cropX'));
    expect(results, [stallPhotosChanged]);
  });

  testWidgets('a photo removed before saving is never uploaded', (
    tester,
  ) async {
    final server = _Server([]);
    final results = await _pump(tester, server);
    await _addPhoto(tester);

    await _edit(tester, 0, 'Remove Photo');
    expect(find.textContaining('0 of 3 added'), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNull);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(server.changes, isEmpty);
    expect(results, [null]);
  });

  testWidgets('removing fades the photo out before it leaves', (tester) async {
    await _pump(tester, _Server(['a', 'b']));
    await tester.tap(find.byKey(const ValueKey('stall-photo-edit-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove Photo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Still there, part way through fading out.
    expect(find.byKey(const ValueKey('stall-photo-box-1')), findsOneWidget);
    final fade = tester.widget<FadeTransition>(
      find
          .ancestor(
            of: find.byKey(const ValueKey('stall-photo-box-0')),
            matching: find.byType(FadeTransition),
          )
          .first,
    );
    expect(fade.opacity.value, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stall-photo-box-1')), findsNothing);
    expect(find.textContaining('1 of 3 added'), findsOneWidget);
  });

  testWidgets('with 3 photos there is nowhere to add another', (tester) async {
    await _pump(tester, _Server(['a', 'b', 'c']));
    expect(find.text('Add Stall Photo'), findsNothing);
    expect(find.textContaining('3 of 3 added'), findsOneWidget);
  });

  testWidgets('a full stall can remove one and add one in a single Save', (
    tester,
  ) async {
    final server = _Server(['a', 'b', 'c']);
    await _pump(tester, server);
    await _edit(tester, 0, 'Remove Photo');
    await _addPhoto(tester);
    await _save(tester);
    // Removed first, so there is room for the new one.
    expect(server.changes, [
      'DELETE /api/vendors/me/photos/a',
      'POST /api/vendors/me/photos',
    ]);
    expect(server.photos.map((photo) => photo['id']), ['b', 'c', 'new1']);
  });

  testWidgets('replacing a photo uploads the new one in its place on Save', (
    tester,
  ) async {
    final server = _Server(['a', 'b', 'c']);
    await _pump(tester, server);
    await _edit(tester, 1, 'Replace Photo');
    await _pickAndConfirm(tester);
    expect(server.changes, isEmpty);
    await _save(tester);
    expect(server.changes, ['PUT /api/vendors/me/photos/b']);
    expect(server.photos.map((photo) => photo['id']), ['a', 'b', 'c']);
  });

  testWidgets('a new photo can be framed again before saving', (tester) async {
    final server = _Server([]);
    await _pump(tester, server);
    await _addPhoto(tester);
    await _edit(tester, 0, 'Adjust Framing');
    expect(find.byType(FramePhotoPage), findsOneWidget);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(server.changes, isEmpty);
  });

  testWidgets('a new photo framed again can reset to its first framing', (
    tester,
  ) async {
    await _pump(tester, _Server([]));
    await _addPhoto(tester);
    await tester.tap(find.byKey(const ValueKey('stall-photo-edit-0')));
    await tester.pumpAndSettle();
    expect(find.text('Reset Framing'), findsNothing);
    await tester.tap(find.text('Adjust Framing'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(FramePhotoPage), const Offset(-200, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    await _edit(tester, 0, 'Reset Framing');
    await tester.tap(find.byKey(const ValueKey('stall-photo-edit-0')));
    await tester.pumpAndSettle();
    expect(find.text('Reset Framing'), findsNothing);
  });

  testWidgets('Undo Changes puts a reframed or replaced photo back to the '
      'saved one', (tester) async {
    final server = _Server(['a', 'b']);
    await _pump(tester, server);
    await _edit(tester, 0, 'Adjust Framing');
    await tester.drag(find.byType(FramePhotoPage), const Offset(-200, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    await _edit(tester, 1, 'Replace Photo');
    await _pickAndConfirm(tester);
    expect(find.textContaining('Not saved'), findsNWidgets(2));

    await _edit(tester, 0, 'Undo Changes');
    await _edit(tester, 1, 'Undo Changes');
    expect(find.textContaining('Not saved'), findsNothing);
    expect(_saveButton(tester).onPressed, isNull);
    expect(server.changes, isEmpty);
  });

  testWidgets('a removed photo can be put back with Undo', (tester) async {
    final server = _Server(['a', 'b']);
    await _pump(tester, server);
    await _edit(tester, 0, 'Remove Photo');
    expect(find.text('Photo removed.'), findsOneWidget);
    expect(find.textContaining('1 of 3 added'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 of 3 added'), findsOneWidget);
    expect(find.text('First Photo'), findsOneWidget);
    expect(_saveButton(tester).onPressed, isNull);
    await _save(tester);
    expect(server.changes, isEmpty);
  });

  testWidgets('reframing a saved photo is sent on Save', (tester) async {
    final server = _Server(['a']);
    await _pump(tester, server);
    await _edit(tester, 0, 'Adjust Framing');
    // Moving the picture changes the framing.
    await tester.drag(find.byType(FramePhotoPage), const Offset(-200, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Not saved'), findsOneWidget);
    await _save(tester);
    expect(server.changes, ['PATCH /api/vendors/me/photos/a']);
  });

  testWidgets('photos can be reordered by menu or by dragging, saved as one '
      'order', (tester) async {
    final server = _Server(['a', 'b', 'c']);
    await _pump(tester, server);
    await _edit(tester, 2, 'Move Up');
    expect(server.changes, isEmpty);

    // Drag the first photo (a) to the end.
    final handle = find.byKey(const ValueKey('stall-photo-drag-0'));
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(kLongPressTimeout);
    // In steps, so the list follows the finger past each photo.
    for (var i = 0; i < 30; i++) {
      await gesture.moveBy(const Offset(0, 50));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    await _save(tester);
    expect(server.changes, ['PUT /api/vendors/me/photos/order']);
    expect(server.photos.map((photo) => photo['id']), ['c', 'b', 'a']);
  });

  testWidgets('leaving with unsaved changes asks first', (tester) async {
    final results = await _pump(tester, _Server(['a', 'b']));
    await _edit(tester, 1, 'Make First Photo');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Discard Changes?'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Keep Editing'), findsOneWidget);
    await tester.tap(find.text('Keep Editing'));
    await tester.pumpAndSettle();
    expect(find.byType(StallPhotosPage), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    final discard = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('stall-photos-discard')),
    );
    final context = tester.element(find.text('Discard Changes?'));
    expect(
      discard.style?.foregroundColor?.resolve({}),
      Theme.of(context).colorScheme.error,
    );
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(StallPhotosPage), findsNothing);
    expect(results, [null]);
  });

  testWidgets('a refused save shows the server message and keeps the draft', (
    tester,
  ) async {
    final server = _Server([]);
    await _pump(tester, server);
    await _addPhoto(tester);
    server.failWith = jsonResponse({
      'error': 'Our server could not upload the photo right now.',
    }, 503);
    await _save(tester);
    expect(
      find.textContaining('Our server could not upload the photo right now.'),
      findsOneWidget,
    );
    expect(find.byTooltip('Try Again'), findsOneWidget);
    // Still there for a vendor who looked away during a slow upload.
    await tester.pump(const Duration(minutes: 2));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Try Again'), findsOneWidget);
    expect(find.textContaining('Not saved'), findsOneWidget);
    expect(find.byType(StallPhotosPage), findsOneWidget);
  });

  testWidgets('the failure strip goes when the page is taken away', (
    tester,
  ) async {
    final server = _Server([]);
    await _pump(tester, server);
    await _addPhoto(tester);
    server.failWith = jsonResponse({'error': 'Nope.'}, 500);
    await _save(tester);
    expect(find.byTooltip('Try Again'), findsOneWidget);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
    expect(find.byTooltip('Try Again'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed load offers Try Again', (tester) async {
    final server = _Server(['a'])
      ..failWith = jsonResponse({'error': 'Something went wrong.'}, 500);
    await _pump(tester, server);
    expect(find.byType(LoadError), findsOneWidget);
    server.failWith = null;
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stall-photo-edit-0')), findsOneWidget);
  });

  testWidgets('leaving without changes returns nothing', (tester) async {
    final results = await _pump(tester, _Server(['a']));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(results, [null]);
  });

  for (final width in [320.0, 360.0, 411.0]) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('the page fits at width $width and x$scale', (tester) async {
        await _pump(
          tester,
          _Server(['a', 'b']),
          size: Size(width, 900),
          textScale: scale,
        );
        expect(tester.takeException(), isNull);
        await tester.drag(
          find.byKey(const ValueKey('stall-photos-page')),
          const Offset(0, -2000),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
}
