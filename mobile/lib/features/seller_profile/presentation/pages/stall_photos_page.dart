import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/photo_backdrop.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/error_text.dart';
import '../../../../core/widgets/failure_snack_bar.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/sheet_heading.dart';
import '../../../listings/domain/listing.dart';
import '../../../listings/presentation/pages/frame_photo_page.dart';
import '../../../listings/presentation/widgets/discard_changes_dialog.dart';
import '../../../listings/presentation/widgets/listing_image.dart';
import '../../../profile/data/photo_picker.dart';
import '../../../profile/domain/photo_crop.dart';
import '../../../profile/presentation/widgets/picture_framer.dart';
import '../../data/vendor_repository.dart';
import '../../domain/stall_photo.dart';

// Sheet rows start at the sheet heading's inset.
const EdgeInsets _sheetRowPadding = EdgeInsets.symmetric(
  horizontal: AppSpacing.lg,
);

const String stallPhotosChanged = 'Stall photos updated.';
const String stallPhotosPartlySaved =
    "Some changes couldn't be saved. Your saved photos are shown.";

// One photo on the page before saving: a saved photo (maybe reframed or
// replaced) or a new one. Nothing is uploaded until Save.
class _Draft {
  _Draft({this.saved, this.fresh, this.crop, PhotoCrop? firstCrop, Key? key})
    : key = key ?? UniqueKey(),
      firstCrop = firstCrop ?? crop,
      freshImage = fresh == null
          ? null
          : MemoryImage(Uint8List.fromList(fresh.bytes));

  // The same photo keeps its key through edits, so it doesn't animate in again.
  final Key key;
  final StallPhoto? saved;
  // A new picture: added, or replacing [saved].
  final PickedPhoto? fresh;
  // Kept once, so redrawing doesn't decode the photo again.
  final MemoryImage? freshImage;
  // The framing to save; null keeps the saved framing.
  final PhotoCrop? crop;
  // A new picture's framing when it was first confirmed, for Reset Framing.
  final PhotoCrop? firstCrop;

  bool get reframed => fresh == null && crop != null && saved != null;

  bool get changed => fresh != null || reframed;

  bool get canAdjust => fresh != null || (saved?.canReframe ?? false);

  // The original and framing that "Adjust Framing" starts from.
  (ImageProvider, PhotoCrop?) get framingSource => fresh != null
      ? (freshImage!, crop)
      : (listingPhotoProvider(saved!.originalUrl!), crop ?? saved!.crop);

  // A new picture whose framing was changed after it was first confirmed.
  bool get canResetFraming =>
      fresh != null && firstCrop != null && !crop!.sameAs(firstCrop);

  _Draft withCrop(PhotoCrop next) {
    // Back to the saved framing counts as no change.
    if (fresh == null && next.sameAs(saved?.crop)) return undone();
    return _Draft(
      saved: saved,
      fresh: fresh,
      crop: next,
      firstCrop: firstCrop,
      key: key,
    );
  }

  // The saved photo and framing as they were before any change here.
  _Draft undone() => _Draft(saved: saved, key: key);
}

// Business Profile's stall photos: up to 3, shown to customers on the stall
// page and in the vendor pane. Photos can be added, replaced, framed,
// reordered and removed freely; Save uploads only what is kept, so photos the
// vendor changes their mind about never use upload credits. The page closes
// with [stallPhotosChanged] after saving.
class StallPhotosPage extends StatefulWidget {
  const StallPhotosPage({
    super.key,
    this.photoPicker,
    this.sizer = decodeImageSize,
  });

  final PhotoPicker? photoPicker;
  final ImageSizer sizer;

  @override
  State<StallPhotosPage> createState() => _StallPhotosPageState();
}

class _StallPhotosPageState extends State<StallPhotosPage> {
  late final VendorRepository _repository;
  late final PhotoPicker _picker = widget.photoPicker ?? DevicePhotoPicker();
  List<StallPhoto>? _saved;
  List<_Draft> _drafts = [];
  // Photos fading out; they leave the list once the animation ends.
  final Set<Key> _removing = {};
  String? _loadError;
  String? _error;
  bool _saving = false;
  // The strip saying a save failed, while it shows.
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _failure;
  late ScaffoldMessengerState _messenger;
  // Something was saved, even if a later step failed.
  bool _savedSome = false;

  @override
  void initState() {
    super.initState();
    _repository = context.read<VendorRepository>();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.of(context);
  }

  void _show(List<StallPhoto> photos) {
    _saved = photos;
    _drafts = [for (final photo in photos) _Draft(saved: photo)];
    _removing.clear();
  }

  @override
  void dispose() {
    // Its Try Again needs this page.
    if (_failure != null) {
      final messenger = _messenger;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (messenger.mounted) _failure?.close();
      });
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final photos = await _repository.fetchStallPhotos();
      if (mounted) setState(() => _show(photos));
    } on ApiException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  List<_Draft> get _kept => [
    for (final draft in _drafts)
      if (!_removing.contains(draft.key)) draft,
  ];

  bool get _hasChanges {
    final saved = _saved;
    if (saved == null) return false;
    final kept = _kept;
    if (kept.length != saved.length) return true;
    for (var i = 0; i < kept.length; i++) {
      if (kept[i].changed || kept[i].saved?.id != saved[i].id) return true;
    }
    return false;
  }

  Future<PhotoSource?> _chooseSource() => showModalBottomSheet<PhotoSource>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: ScrollEdgeFade(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SheetHeading('Add a Photo'),
              ListTile(
                contentPadding: _sheetRowPadding,
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Choose from Gallery'),
                onTap: () => Navigator.pop(context, PhotoSource.gallery),
              ),
              ListTile(
                contentPadding: _sheetRowPadding,
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('Take a Photo'),
                onTap: () => Navigator.pop(context, PhotoSource.camera),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  // The "Photo removed. Undo" message goes once the vendor moves on, so it
  // never covers the framing page's Confirm button.
  void _hideUndo() => ScaffoldMessenger.of(context).hideCurrentSnackBar();

  // Picks and frames a new photo. Null when the vendor backs out.
  Future<(PickedPhoto, PhotoCrop)?> _pickAndFrame() async {
    _hideUndo();
    final source = await _chooseSource();
    if (source == null || !mounted) return null;
    setState(() => _error = null);
    final PickedPhoto? picked;
    try {
      picked = await _picker.pick(source);
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't open the photo picker.");
      return null;
    }
    if (picked == null || !mounted) return null;
    final image = MemoryImage(Uint8List.fromList(picked.bytes));
    final crop = await openFramePhoto(context, image, sizer: widget.sizer);
    if (crop == null || !mounted) return null;
    return (picked, crop);
  }

  Future<void> _add() async {
    final chosen = await _pickAndFrame();
    if (chosen == null) return;
    final (picked, crop) = chosen;
    setState(() => _drafts = [..._drafts, _Draft(fresh: picked, crop: crop)]);
  }

  // A new photo takes the old one's place.
  Future<void> _replace(_Draft draft) async {
    final chosen = await _pickAndFrame();
    if (chosen == null) return;
    final (picked, crop) = chosen;
    _swap(
      draft,
      _Draft(saved: draft.saved, fresh: picked, crop: crop, key: draft.key),
    );
  }

  Future<void> _adjust(_Draft draft) async {
    _hideUndo();
    final (image, crop) = draft.framingSource;
    final next = await openFramePhoto(
      context,
      image,
      initialCrop: crop,
      sizer: widget.sizer,
    );
    if (next == null || !mounted) return;
    _swap(draft, draft.withCrop(next));
  }

  void _swap(_Draft old, _Draft next) => setState(() {
    _drafts = [for (final draft in _drafts) draft == old ? next : draft];
  });

  void _remove(_Draft draft) => setState(() => _removing.add(draft.key));

  // Called once a removed photo has faded out. Undo puts it back where it was.
  void _removed(_Draft draft) {
    final index = _drafts.indexOf(draft);
    setState(() {
      _drafts = [
        for (final item in _drafts)
          if (item != draft) item,
      ];
      _removing.remove(draft.key);
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Photo removed.'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => _restore(draft, index),
          ),
        ),
      );
  }

  void _restore(_Draft draft, int index) {
    if (!mounted || _saving || _drafts.contains(draft)) return;
    if (_kept.length >= StallPhoto.max) return;
    setState(() {
      final drafts = [..._drafts];
      drafts.insert(
        index.clamp(0, drafts.length),
        _Draft(
          saved: draft.saved,
          fresh: draft.fresh,
          crop: draft.crop,
          firstCrop: draft.firstCrop,
        ),
      );
      _drafts = drafts;
    });
  }

  // [to] is the new position once the photo has been taken out.
  void _reorder(int from, int to) => setState(() {
    final drafts = [..._drafts];
    final moved = drafts.removeAt(from);
    drafts.insert(to, moved);
    _drafts = drafts;
  });

  void _move(_Draft draft, int by) {
    final from = _drafts.indexOf(draft);
    final to = from + by;
    if (to < 0 || to >= _drafts.length) return;
    _reorder(from, to);
  }

  Future<void> _showActions(_Draft draft) async {
    final index = _drafts.indexOf(draft);
    final action = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ScrollEdgeFade(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SheetHeading(index == 0 ? 'First Photo' : 'Photo ${index + 1}'),
                ListTile(
                  contentPadding: _sheetRowPadding,
                  leading: const Icon(Icons.photo_library_outlined),
                  title: const Text('Replace Photo'),
                  onTap: () => Navigator.pop(context, 'replace'),
                ),
                if (draft.canAdjust)
                  ListTile(
                    contentPadding: _sheetRowPadding,
                    leading: const Icon(Icons.crop),
                    title: const Text('Adjust Framing'),
                    onTap: () => Navigator.pop(context, 'adjust'),
                  ),
                if (draft.canResetFraming)
                  ListTile(
                    contentPadding: _sheetRowPadding,
                    leading: const Icon(Icons.restart_alt),
                    title: const Text('Reset Framing'),
                    onTap: () => Navigator.pop(context, 'reset'),
                  ),
                if (draft.changed && draft.saved != null)
                  ListTile(
                    contentPadding: _sheetRowPadding,
                    leading: const Icon(Icons.undo),
                    title: const Text('Undo Changes'),
                    subtitle: const Text('Back to the saved photo'),
                    onTap: () => Navigator.pop(context, 'undo'),
                  ),
                if (index > 0)
                  ListTile(
                    contentPadding: _sheetRowPadding,
                    leading: const Icon(Icons.arrow_upward),
                    title: Text(index == 1 ? 'Make First Photo' : 'Move Up'),
                    onTap: () => Navigator.pop(context, 'up'),
                  ),
                if (index < _drafts.length - 1)
                  ListTile(
                    contentPadding: _sheetRowPadding,
                    leading: const Icon(Icons.arrow_downward),
                    title: const Text('Move Down'),
                    onTap: () => Navigator.pop(context, 'down'),
                  ),
                ListTile(
                  contentPadding: _sheetRowPadding,
                  iconColor: Theme.of(context).colorScheme.error,
                  textColor: Theme.of(context).colorScheme.error,
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('Remove Photo'),
                  onTap: () => Navigator.pop(context, 'remove'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'replace':
        await _replace(draft);
      case 'adjust':
        await _adjust(draft);
      case 'reset':
        _swap(draft, draft.withCrop(draft.firstCrop!));
      case 'undo':
        _swap(draft, draft.undone());
      case 'up':
        _move(draft, -1);
      case 'down':
        _move(draft, 1);
      case 'remove':
        _remove(draft);
    }
  }

  // Removals first (so a full stall has room), then replacements, framing
  // and new photos, then the order.
  Future<void> _save() async {
    if (!mounted) return;
    _hideUndo();
    final saved = _saved!;
    final kept = _kept;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      var photos = saved;
      final keptIds = {for (final draft in kept) draft.saved?.id};
      for (final photo in saved) {
        if (!keptIds.contains(photo.id)) {
          photos = await _repository.removeStallPhoto(photo.id!);
          _savedSome = true;
        }
      }
      final ids = <String>[];
      for (final draft in kept) {
        final savedId = draft.saved?.id;
        final fresh = draft.fresh;
        if (savedId != null && fresh != null) {
          photos = await _repository.replaceStallPhoto(
            savedId,
            bytes: fresh.bytes,
            filename: fresh.filename,
            crop: draft.crop!,
          );
          _savedSome = true;
          ids.add(savedId);
        } else if (savedId != null && draft.reframed) {
          photos = await _repository.reframeStallPhoto(savedId, draft.crop!);
          _savedSome = true;
          ids.add(savedId);
        } else if (savedId != null) {
          ids.add(savedId);
        } else {
          final before = {for (final photo in photos) photo.id};
          photos = await _repository.addStallPhoto(
            bytes: fresh!.bytes,
            filename: fresh.filename,
            crop: draft.crop!,
          );
          _savedSome = true;
          ids.add(photos.firstWhere((photo) => !before.contains(photo.id)).id!);
        }
      }
      final order = [for (final photo in photos) photo.id!];
      if (order.join(',') != ids.join(',')) {
        await _repository.reorderStallPhotos(ids);
        _savedSome = true;
      }
      if (mounted) Navigator.of(context).pop(stallPhotosChanged);
    } on ApiException catch (e) {
      if (!mounted) return;
      _saveFailed(e.message);
    } catch (_) {
      _saveFailed(ServerMessages.unreadable);
    }
  }

  // One slim strip with Try Again, whatever went wrong, timeouts included.
  Future<void> _saveFailed(String reason) async {
    if (!mounted) return;
    setState(() => _saving = false);
    final strip = _failure = showFailureSnackBar(
      context,
      what: "Couldn't save your stall photos.",
      reason: _savedSome ? '$stallPhotosPartlySaved $reason' : reason,
      onRetry: _save,
      // A slow upload can fail over a minute later, when nobody is looking.
      stays: true,
    );
    unawaited(
      strip.closed.then((_) {
        if (_failure == strip) _failure = null;
      }),
    );
    // Shows what is saved now, so the page never claims more than it has.
    if (_savedSome) await _load();
  }

  Future<void> _leave() async {
    if (_saving) return;
    _hideUndo();
    if (_hasChanges) {
      final discard = await confirmDiscardChanges(
        context,
        message: "Your stall photo changes haven't been saved.",
        discardKey: const ValueKey('stall-photos-discard'),
      );
      if (!discard || !mounted) return;
    }
    Navigator.of(context).pop(_savedSome ? stallPhotosChanged : null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final saved = _saved;
    final kept = _kept;
    final canAdd = saved != null && kept.length < StallPhoto.max && !_saving;

    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Stall Photos'),
          leading: BackButton(onPressed: _leave),
        ),
        body: SafeArea(
          child: ScrollEdgeFade(
            child: ListView(
              key: const ValueKey('stall-photos-page'),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                0,
                AppSpacing.lg,
                AppSpacing.lg,
              ),
              children: [
                Text(
                  'Add up to 3 photos of your stall, such as the counter, '
                  'signboard or seating. The first one shows first. Photos are '
                  'only uploaded when you tap Save.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                if (saved == null && _loadError != null)
                  LoadError(
                    title: "Couldn't load your stall photos",
                    message: _loadError!,
                    onRetry: _load,
                  )
                else if (saved == null)
                  const Padding(
                    padding: EdgeInsets.all(AppSpacing.xl),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else ...[
                  ReorderableListView.builder(
                    key: const ValueKey('stall-photo-list'),
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    itemCount: _drafts.length,
                    onReorderItem: _saving ? (_, _) {} : _reorder,
                    itemBuilder: (context, index) {
                      final draft = _drafts[index];
                      final position = kept.indexOf(draft);
                      return _Collapse(
                        key: draft.key,
                        collapsing: _removing.contains(draft.key),
                        onCollapsed: () => _removed(draft),
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.md),
                          child: _PhotoSlot(
                            draft: draft,
                            index: index,
                            label: position == 0
                                ? 'First Photo'
                                : '${position + 1}',
                            enabled: !_saving,
                            onEdit: () => _showActions(draft),
                          ),
                        ),
                      );
                    },
                  ),
                  if (canAdd)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: _AddSlot(onTap: _add),
                    ),
                  Text(
                    '${kept.length} of ${StallPhoto.max} added. JPEG, PNG or '
                    'WebP, up to 5 MB each.${kept.length > 1 ? ' Hold and drag a photo to reorder.' : ''}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.textMuted,
                    ),
                  ),
                  if (_error case final message?) ...[
                    const SizedBox(height: AppSpacing.sm),
                    ErrorText(message),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  AppButton(
                    key: const ValueKey('stall-photos-save'),
                    label: 'Save',
                    isLoading: _saving,
                    onPressed: _hasChanges && !_saving ? _save : null,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// On a wide screen (a foldable opened) a photo box narrows rather than take
// more than about a third of the screen's height, so Save stays near.
Widget _photoBox(BuildContext context, Widget child) {
  final size = MediaQuery.sizeOf(context);
  final box = AspectRatio(aspectRatio: Listing.photoAspect, child: child);
  if (size.width < 600) return box;
  return Center(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: size.height * 0.3),
      child: box,
    ),
  );
}

// Shrinks and fades a removed photo out (or a new one in) instead of it
// vanishing at once.
class _Collapse extends StatefulWidget {
  const _Collapse({
    super.key,
    required this.collapsing,
    required this.onCollapsed,
    required this.child,
  });

  final bool collapsing;
  final VoidCallback onCollapsed;
  final Widget child;

  @override
  State<_Collapse> createState() => _CollapseState();
}

class _CollapseState extends State<_Collapse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  )..forward();
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  @override
  void didUpdateWidget(_Collapse old) {
    super.didUpdateWidget(old);
    if (widget.collapsing && !old.collapsing) {
      _controller.reverse().whenComplete(() {
        if (mounted && widget.collapsing) widget.onCollapsed();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizeTransition(
      sizeFactor: _curve,
      alignment: Alignment.topCenter,
      child: FadeTransition(
        opacity: _curve,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.92, end: 1).animate(_curve),
          child: widget.child,
        ),
      ),
    );
  }
}

class _PhotoSlot extends StatelessWidget {
  const _PhotoSlot({
    required this.draft,
    required this.index,
    required this.label,
    required this.enabled,
    required this.onEdit,
  });

  final _Draft draft;
  final int index;
  final String label;
  final bool enabled;
  final VoidCallback onEdit;

  Widget _image() {
    final fresh = draft.freshImage;
    if (fresh != null) return _Cropped(image: fresh, crop: draft.crop!);
    final saved = draft.saved!;
    if (draft.reframed && saved.originalUrl != null) {
      return _Cropped(
        image: listingPhotoProvider(saved.originalUrl!),
        crop: draft.crop!,
      );
    }
    return ListingImage(
      url: saved.url,
      placeholderUrl: saved.thumbUrl,
      category: null,
    );
  }

  @override
  Widget build(BuildContext context) {
    return _photoBox(
      context,
      PhotoBorder(
        show: true,
        radius: AppRadius.lg,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: ValueKey('stall-photo-box-$index'),
            onTap: enabled ? onEdit : null,
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(child: _image()),
                Positioned(
                  left: AppSpacing.sm,
                  top: AppSpacing.sm,
                  child: _Badge(text: label, unsaved: draft.changed),
                ),
                Positioned(
                  right: AppSpacing.xs,
                  top: AppSpacing.xs,
                  child: ReorderableDragStartListener(
                    index: index,
                    enabled: enabled,
                    child: Semantics(
                      label: 'Hold and drag to reorder',
                      child: _RoundIcon(
                        key: ValueKey('stall-photo-drag-$index'),
                        icon: Icons.drag_indicator,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: AppSpacing.sm,
                  bottom: AppSpacing.sm,
                  // A pill on the photo: it stops growing early, like the
                  // tags, and keeps its 48 dp tap area.
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: LargeText.ribbonCap,
                    child: FilledButton.icon(
                      key: ValueKey('stall-photo-edit-$index'),
                      // The theme makes buttons full width; this one sits on
                      // the photo. Solid white with a shadow and a green edge,
                      // so it stands out on any picture, busy or plain.
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 40),
                        backgroundColor: Theme.of(context).colorScheme.surface,
                        foregroundColor: Theme.of(context).colorScheme.primary,
                        // Also solid while a save is under way, when it can't
                        // be pressed (a disabled button is nearly see-through).
                        disabledBackgroundColor: Theme.of(context)
                            .colorScheme
                            .surface,
                        disabledForegroundColor: AppColors.textMuted,
                        elevation: 3,
                        shadowColor: Colors.black,
                        side: BorderSide(
                          color: Theme.of(context).colorScheme.primary,
                          width: 1.5,
                        ),
                      ),
                      onPressed: enabled ? onEdit : null,
                      icon: LargeText.buttonLead(
                        context,
                        const Icon(Icons.edit_outlined),
                      ),
                      label: const Text('Edit', textAlign: TextAlign.center),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AddSlot extends StatelessWidget {
  const _AddSlot({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return _photoBox(
      context,
      Material(
        color: AppColors.field,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('stall-photo-add'),
          onTap: onTap,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.add_a_photo_outlined,
                  size: LargeText.icon(context, 36),
                  color: colors.primary,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Add Stall Photo',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Shows only the framed part of [image], filling the box.
class _Cropped extends StatelessWidget {
  const _Cropped({required this.image, required this.crop});

  final ImageProvider image;
  final PhotoCrop crop;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth / crop.width;
        final height = constraints.maxHeight / crop.height;
        return ClipRect(
          child: Stack(
            children: [
              // Clear parts of a picture (a PNG cut-out, say) show the same
              // light green customers see behind it, not the green border.
              const Positioned.fill(child: PhotoBackdrop()),
              Positioned(
                left: -crop.x * width,
                top: -crop.y * height,
                width: width,
                height: height,
                child: Image(
                  key: const ValueKey('stall-photo-preview'),
                  image: image,
                  fit: BoxFit.fill,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) =>
                      const ColoredBox(color: AppColors.field),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({super.key, required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.xs),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surface.withValues(alpha: 0.9),
          shape: BoxShape.circle,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Icon(icon, size: 22),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.unsaved});

  final String text;
  final bool unsaved;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        // A tag on the photo, so it stops growing early.
        child: Text(
          unsaved ? '$text · Not saved' : text,
          textScaler: LargeText.ribbonScaler(context),
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
