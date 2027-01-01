import 'dart:math' as math;
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/widgets/page_app_bar.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/close_after_save.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/error_text.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../data/photo_picker.dart';
import '../../data/profile_repository.dart';
import '../../domain/photo_crop.dart';
import '../../domain/user_profile.dart';
import '../widgets/picture_framer.dart';
import '../widgets/profile_avatar.dart';
import '../widgets/profile_heading.dart';
import '../../../listings/presentation/widgets/discard_changes_dialog.dart';
import '../../../listings/presentation/widgets/listing_image.dart';

// The one place to add, frame, replace or remove the profile picture.
// Confirm saves straight away and closes with the saved profile; leaving
// without confirming changes nothing.
class EditPicturePage extends StatefulWidget {
  const EditPicturePage({
    super.key,
    required this.profile,
    this.photoPicker,
    this.sizer = decodeImageSize,
  });

  final UserProfile profile;
  final PhotoPicker? photoPicker;
  final ImageSizer sizer;

  @override
  State<EditPicturePage> createState() => _EditPicturePageState();
}

// What the page is showing: no picture, the saved one, or a new one.
enum _Shown { none, saved, fresh }

class _EditPicturePageState extends State<EditPicturePage> {
  late final PhotoPicker _picker = widget.photoPicker ?? DevicePhotoPicker();

  late _Shown _shown;
  PickedPhoto? _fresh;
  // Kept once per picture, so redrawing while framing doesn't decode it again.
  MemoryImage? _freshImage;
  PhotoCrop _crop = PhotoCrop.whole;
  // The saved picture's framing as first shown, to tell whether it moved.
  PhotoCrop? _savedFraming;
  // Changes whenever a different picture is shown, so the frame starts over.
  int _version = 0;
  bool _isSaving = false;
  String? _error;

  UserProfile get _profile => widget.profile;

  bool get _hadPicture => _profile.photoUrl != null;

  @override
  void initState() {
    super.initState();
    _startOver();
  }

  void _startOver() {
    _shown = _hadPicture ? _Shown.saved : _Shown.none;
    _fresh = null;
    _freshImage = null;
    _crop = _profile.photoCrop ?? PhotoCrop.whole;
    _savedFraming = null;
    _version++;
    _error = null;
  }

  // Older pictures were saved without their original, so they can't be
  // framed again; a new picture can.
  bool get _canMove =>
      _shown == _Shown.fresh ||
      (_shown == _Shown.saved && _profile.canReframePhoto);

  ImageProvider? get _image => switch (_shown) {
    _Shown.none => null,
    _Shown.fresh => _freshImage,
    _Shown.saved => NetworkImage(
      _profile.photoOriginalUrl ?? _profile.photoUrl!,
    ),
  };

  bool get _hasChanges => switch (_shown) {
    _Shown.fresh => true,
    _Shown.none => _hadPicture,
    _Shown.saved =>
      _profile.canReframePhoto &&
          _savedFraming != null &&
          !_crop.sameAs(_savedFraming),
  };

  Future<void> _pick(PhotoSource source) async {
    setState(() => _error = null);
    final PickedPhoto? picked;
    try {
      picked = await _picker.pick(source);
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't open the photo picker.");
      return;
    }
    if (picked == null || !mounted) return;
    final image = MemoryImage(Uint8List.fromList(picked.bytes));
    setState(() {
      _shown = _Shown.fresh;
      _fresh = picked;
      _freshImage = image;
      _crop = PhotoCrop.whole;
      _version++;
    });
  }

  void _remove() => setState(() {
    _shown = _Shown.none;
    _fresh = null;
    _freshImage = null;
    _version++;
    _error = null;
  });

  void _undo() => setState(_startOver);

  Future<void> _confirm() async {
    setState(() {
      _isSaving = true;
      _error = null;
    });
    final repository = context.read<ProfileRepository>();
    try {
      final saved = switch (_shown) {
        _Shown.fresh => await repository.uploadPhoto(
          _fresh!.bytes,
          _fresh!.filename,
          _crop,
        ),
        _Shown.saved => await repository.reframePhoto(_crop),
        _Shown.none => await repository.removePhoto(),
      };
      // Loaded before closing, so the new picture shows at once.
      final url = saved.photoUrl;
      if (url != null && mounted) {
        await precacheImage(
          listingPhotoProvider(url),
          context,
          onError: (_, _) {},
        ).timeout(const Duration(seconds: 10), onTimeout: () {});
      }
      if (mounted) closeAfterSave(context, saved);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  // The small preview needs the room of a tall phone. On a short one it would
  // push the buttons out of view, and the crop circle shows the same picture.
  static bool _showsPreview(BuildContext context, double height) =>
      height >= 590 * math.max(1, LargeText.scaleOf(context));

  Future<void> _leave() async {
    if (_hasChanges && !_isSaving) {
      final discard = await confirmDiscardChanges(
        context,
        message: "Your new picture hasn't been saved.",
      );
      if (!discard) return;
    }
    if (mounted) closeAfterSave<UserProfile>(context);
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    final name = _profile.user.name;
    final caption = PageCaption(
      _canMove
          ? 'Drag to move. Pinch or use the slider to zoom.'
          : image == null
          ? 'Choose a picture or take a photo.'
          : 'Choose a new picture to change the framing.',
    );
    // At large text the how-to line would take the picture's room, so it
    // goes under the picture with the buttons.
    final captionOnTop = !LargeText.isLarge(context);
    return PopScope<UserProfile>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: pageAppBar(context, title: 'Edit Profile Picture'),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              0,
            ),
            // The buttons keep the room they need (scrolling when the screen
            // is short) and the picture takes the rest.
            child: LayoutBuilder(
              builder: (context, box) => CustomMultiChildLayout(
                delegate: _PictureLayout(
                  // The crop circle (at least 180 dp) and its zoom slider.
                  minPicture: 180 + 56,
                ),
                children: [
                  LayoutId(
                    id: _Part.caption,
                    child: captionOnTop ? caption : const SizedBox.shrink(),
                  ),
                  LayoutId(
                    id: _Part.picture,
                    child: Center(
                      child: image == null
                          ? FittedBox(
                              fit: BoxFit.scaleDown,
                              child: _NoPicture(name: name),
                            )
                          : PictureFramer(
                              key: ValueKey(_version),
                              image: image,
                              // A new picture starts centred.
                              initialCrop: _shown == _Shown.fresh
                                  ? null
                                  : _crop,
                              canMove: _canMove,
                              sizer: widget.sizer,
                              onCrop: (crop) => setState(() {
                                _crop = crop;
                                if (_shown == _Shown.saved) {
                                  _savedFraming ??= crop;
                                }
                              }),
                            ),
                    ),
                  ),
                  LayoutId(
                    id: _Part.controls,
                    child: ScrollEdgeFade(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!captionOnTop) ...[
                              caption,
                              const SizedBox(height: AppSpacing.md),
                            ],
                            if (_showsPreview(context, box.maxHeight)) ...[
                              Row(
                                children: [
                                  ProfileAvatar(
                                    name: name,
                                    preview: image,
                                    previewCrop: _crop,
                                    size: 64,
                                  ),
                                  const SizedBox(width: AppSpacing.md),
                                  const Expanded(
                                    child: Text(
                                      'Preview',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.sm),
                            ],
                            // A button that would wrap onto its own line fills it, so at
                            // large text they stack full width.
                            _PhotoActions(
                              children: [
                                TextButton.icon(
                                  onPressed: _isSaving
                                      ? null
                                      : () => _pick(PhotoSource.gallery),
                                  icon: LargeText.buttonLead(
                                    context,
                                    const Icon(Icons.photo_library_outlined),
                                  ),
                                  label: const Text(
                                    'Choose from Gallery',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: _isSaving
                                      ? null
                                      : () => _pick(PhotoSource.camera),
                                  icon: LargeText.buttonLead(
                                    context,
                                    const Icon(Icons.photo_camera_outlined),
                                  ),
                                  label: const Text(
                                    'Take a Photo',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                                if (image != null)
                                  TextButton.icon(
                                    // Red, as it throws the picture away.
                                    style: TextButton.styleFrom(
                                      foregroundColor: Theme.of(context)
                                          .colorScheme
                                          .error,
                                      overlayColor: Colors.transparent,
                                    ),
                                    onPressed: _isSaving ? null : _remove,
                                    icon: LargeText.buttonLead(
                                      context,
                                      const Icon(Icons.delete_outline),
                                    ),
                                    label: const Text(
                                      'Remove Picture',
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            ErrorText(_error),
                            AppButton(
                              label: 'Confirm',
                              isLoading: _isSaving,
                              onPressed: _hasChanges ? _confirm : null,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            TextButton.icon(
                              onPressed: _hasChanges && !_isSaving
                                  ? _undo
                                  : null,
                              icon: LargeText.buttonLead(
                                context,
                                const Icon(Icons.undo),
                              ),
                              label: const Text(
                                'Undo',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _Part { caption, picture, controls }

class _PictureLayout extends MultiChildLayoutDelegate {
  _PictureLayout({required this.minPicture});

  // The picture keeps at least this much height; below it the buttons
  // scroll instead. When even that leaves the buttons less than
  // [_minControls], the picture gives way, so a button always shows.
  final double minPicture;

  static const double _minControls = 120;

  static const double _gap = AppSpacing.md;

  @override
  void performLayout(Size size) {
    final width = BoxConstraints.tightFor(width: size.width);
    final caption = layoutChild(
      _Part.caption,
      width.copyWith(minHeight: 0, maxHeight: size.height),
    ).height;
    final captionGap = caption > 0 ? _gap : 0.0;
    final room = size.height - caption - captionGap - _gap;
    final controls = layoutChild(
      _Part.controls,
      BoxConstraints(
        minWidth: size.width,
        maxWidth: size.width,
        maxHeight: math.max(math.min(_minControls, room), room - minPicture),
      ),
    ).height;
    final picture = (room - controls).clamp(0.0, double.infinity);
    layoutChild(_Part.picture, BoxConstraints.tight(Size(size.width, picture)));
    positionChild(_Part.caption, Offset.zero);
    positionChild(_Part.picture, Offset(0, caption + captionGap));
    positionChild(
      _Part.controls,
      Offset(0, caption + captionGap + picture + _gap),
    );
  }

  @override
  bool shouldRelayout(_PictureLayout oldDelegate) =>
      oldDelegate.minPicture != minPicture;
}

class _PhotoActions extends StatelessWidget {
  const _PhotoActions({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (LargeText.isCompact(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    }
    return Wrap(alignment: WrapAlignment.center, children: children);
  }
}

class _NoPicture extends StatelessWidget {
  const _NoPicture({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ProfileAvatar(name: name, size: 160),
        const SizedBox(height: AppSpacing.md),
        const Text(
          'No profile picture',
          style: TextStyle(color: AppColors.textMuted),
        ),
      ],
    );
  }
}

// Opens the page. Returns the saved profile, or null if nothing was saved.
Future<UserProfile?> openEditPicture(
  BuildContext context,
  UserProfile profile, {
  PhotoPicker? photoPicker,
  ImageSizer sizer = decodeImageSize,
}) => Navigator.of(context).push<UserProfile>(
  MaterialPageRoute(
    builder: (_) => EditPicturePage(
      profile: profile,
      photoPicker: photoPicker,
      sizer: sizer,
    ),
  ),
);
