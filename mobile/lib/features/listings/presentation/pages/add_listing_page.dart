import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/error_text.dart';
import '../../../../core/widgets/failure_snack_bar.dart';
import '../../../../core/widgets/info_box.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../profile/data/photo_picker.dart';
import '../../../profile/presentation/widgets/picture_framer.dart';
import '../../data/listing_repository.dart';
import '../../domain/listing.dart';
import '../../domain/listing_repeat.dart';
import '../../domain/listing_validators.dart';
import '../../domain/pickup_times.dart';
import '../widgets/allergen_picker.dart';
import '../widgets/category_picker.dart';
import '../widgets/discard_changes_dialog.dart';
import '../widgets/icon_text_field.dart';
import '../widgets/active_orders_note.dart';
import '../widgets/listing_photo_field.dart';
import '../widgets/pickup_day_choice.dart';
import '../widgets/repeat_settings.dart';
import '../widgets/stock_changed_dialog.dart';
import '../../../vendor_orders/presentation/widgets/vendor_layout.dart';
import '../../../../core/widgets/dialog_buttons.dart';

typedef TimePicker = Future<TimeOfDay?> Function(
  BuildContext context,
  TimeOfDay initial,
);

Future<TimeOfDay?> _materialTimePicker(
  BuildContext context,
  TimeOfDay initial,
) => showTimePicker(context: context, initialTime: initial);

DateTime _systemNow() => DateTime.now();

typedef ListingOpener = Future<Listing?> Function(
  BuildContext context,
  Listing listing,
);

Future<Listing?> _openNothing(BuildContext context, Listing listing) async =>
    null;

class AddListingPage extends StatefulWidget {
  const AddListingPage({
    super.key,
    this.timePicker = _materialTimePicker,
    this.now = _systemNow,
    this.existing = const [],
    this.onOpenExisting = _openNothing,
    this.onRelistExisting = _openNothing,
    this.editing,
    this.onViewOrders,
    this.photoPicker,
    this.sizer = decodeImageSize,
  });

  final PhotoPicker? photoPicker;
  final ImageSizer sizer;

  // Edits this listing instead of adding a new one.
  final Listing? editing;
  // Opens the vendor's Orders tab from the locked pickup time note.
  final void Function(BuildContext context)? onViewOrders;
  final TimePicker timePicker;
  final DateTime Function() now;
  // The vendor's listings, checked for the same name before saving.
  final List<Listing> existing;
  // Open over this form; coming back returns to the form as it was.
  final ListingOpener onOpenExisting;
  // Returns the listing if it was relisted, which also closes this form.
  final ListingOpener onRelistExisting;

  @override
  State<AddListingPage> createState() => _AddListingPageState();
}

// What was typed into a new listing when the session ended, so the form can be
// filled in again after logging back in. Kept for this app run only.
class _KeptDraft {
  _KeptDraft({
    required this.userId,
    required this.texts,
    required this.category,
    required this.isHalal,
    required this.allergens,
    required this.photo,
    required this.day,
    required this.start,
    required this.end,
    required this.repeats,
    required this.repeatDays,
  });

  final String? userId;
  final List<String> texts;
  final String? category;
  final bool? isHalal;
  final Set<String> allergens;
  final ListingPhotoDraft photo;
  final PickupDay day;
  final TimeOfDay start;
  final TimeOfDay end;
  final bool repeats;
  final Set<int> repeatDays;
}

class _AddListingPageState extends State<AddListingPage> {
  static _KeptDraft? _kept;

  final _formKey = GlobalKey<FormState>();
  final _saveKey = GlobalKey();
  bool _restored = false;
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _originalPrice = TextEditingController();
  final _discountedPrice = TextEditingController();
  final _stock = TextEditingController();
  final _otherAllergens = TextEditingController();

  String? _category;
  bool? _isHalal;
  late PickupDay _day;
  late TimeOfDay _start;
  late TimeOfDay _end;
  String? _timeError;
  final Set<String> _allergens = {};
  ListingPhotoDraft _photo = ListingPhotoDraft.keep;
  late final RepeatDraft _repeat = RepeatDraft(widget.editing?.repeat);

  bool _submitted = false;
  bool _isSaving = false;
  bool _isSuggesting = false;
  bool _usedAi = false;
  bool _aiFoundNothing = false;
  bool _allergensConfirmed = false;
  String? _aiError;
  String? _error;

  // Edit mode only.
  late int _expectedStock = widget.editing?.quantityAvailable ?? 0;
  int _activeOrders = 0;
  int _unpaidOrders = 0;
  String _initial = '';

  bool get _isEditing => widget.editing != null;

  // Where Save scrolls to when that part of the form needs fixing.
  final _titleKey = GlobalKey();
  final _descriptionKey = GlobalKey();
  final _categoryKey = GlobalKey();
  final _halalKey = GlobalKey();
  final _originalPriceKey = GlobalKey();
  final _discountedPriceKey = GlobalKey();
  final _stockKey = GlobalKey();
  final _pickupKey = GlobalKey();
  final _repeatKey = GlobalKey();
  final _allergensKey = GlobalKey();
  final _titleField = GlobalKey<FormFieldState<String>>();
  final _descriptionField = GlobalKey<FormFieldState<String>>();

  // The vendor's other listings, checked for the same name.
  late List<Listing> _names = [
    for (final listing in widget.existing)
      if (listing.id != widget.editing?.id) listing,
  ];

  late final AuthProvider? _auth = context.read<AuthProvider?>();
  late final String? _userId = _auth?.user?.id;

  @override
  void initState() {
    super.initState();
    _userId;
    final editing = widget.editing;
    if (editing == null) {
      _defaultPickup();
      _restoreKept();
    } else {
      _fill(editing);
      _loadForEdit(editing.id);
    }
    _initial = _snapshot();
    for (final field in [
      _title,
      _description,
      _originalPrice,
      _discountedPrice,
      _stock,
      _otherAllergens,
      _repeat.stock,
    ]) {
      field.addListener(_edited);
    }
    // Rebuild as the name changes so a same-item note can show straight away.
    _title.addListener(_nameChanged);
  }

  void _defaultPickup() {
    final now = widget.now();
    _day = PickupTimes.defaultDay(now);
    final start = PickupTimes.defaultStartOn(_day, now);
    _start = TimeOfDay.fromDateTime(start);
    _end = TimeOfDay.fromDateTime(PickupTimes.defaultEnd(start));
  }

  List<TextEditingController> get _texts => [
    _title,
    _description,
    _originalPrice,
    _discountedPrice,
    _stock,
    _otherAllergens,
    _repeat.stock,
  ];

  void _keepDraft() {
    _kept = _KeptDraft(
      userId: _userId,
      texts: [for (final field in _texts) field.text],
      category: _category,
      isHalal: _isHalal,
      allergens: {..._allergens},
      photo: _photo,
      day: _day,
      start: _start,
      end: _end,
      repeats: _repeat.on,
      repeatDays: {..._repeat.days},
    );
  }

  // Fills a new form with what was typed before the session ended; used
  // once, and only for the same account.
  void _restoreKept() {
    final kept = _kept;
    if (kept == null || kept.userId != _userId) return;
    _kept = null;
    for (final (index, field) in _texts.indexed) {
      field.text = kept.texts[index];
    }
    _category = kept.category;
    _isHalal = kept.isHalal;
    _allergens.addAll(kept.allergens);
    _photo = kept.photo;
    _day = kept.day;
    _start = kept.start;
    _end = kept.end;
    _repeat.on = kept.repeats;
    _repeat.days
      ..clear()
      ..addAll(kept.repeatDays);
    _restored = true;
  }

  void _clearRestored() => setState(() {
    for (final field in _texts) {
      field.clear();
    }
    _category = null;
    _isHalal = null;
    _allergens.clear();
    _photo = ListingPhotoDraft.keep;
    _defaultPickup();
    _timeError = null;
    _repeat.on = false;
    _repeat.days.addAll(ListingRepeat.everyDay);
    _restored = false;
  });

  // Server or connection trouble gets the slim failure strip with Try Again;
  // a refusal (a rule the listing broke) shows by Save with Save in view.
  // An ended session keeps a new listing's details for after logging in.
  void _saveFailed(ApiException e) {
    if (!mounted) return;
    if (e.statusCode == 401 && !_isEditing) _keepDraft();
    final retryable =
        e.statusCode == null || e.statusCode! >= 500 || e.statusCode == 429;
    if (retryable) {
      setState(() => _error = null);
      showFailureSnackBar(
        context,
        what: _isEditing
            ? "Couldn't save your changes."
            : "Couldn't save the listing.",
        reason: e.message,
        onRetry: _submit,
      );
      return;
    }
    setState(() => _error = e.message);
    _scrollTo(_saveKey, alignment: 1);
  }

  void _fill(Listing listing) {
    _title.text = listing.title;
    _description.text = listing.description ?? '';
    _originalPrice.text = listing.originalPrice.toStringAsFixed(2);
    _discountedPrice.text = listing.discountedPrice.toStringAsFixed(2);
    _stock.text = '${listing.quantityAvailable}';
    _category = listing.category;
    _isHalal = listing.isHalal;
    _allergens.addAll(listing.allergens);
    _otherAllergens.text = listing.otherAllergens.join(', ');
    _day = PickupTimes.dayOf(listing.pickupStart, widget.now());
    _start = TimeOfDay.fromDateTime(listing.pickupStart);
    _end = TimeOfDay.fromDateTime(listing.pickupEnd);
  }

  Future<void> _loadOrders(String id) async {
    final repository = context.read<ListingRepository>();
    try {
      final own = await repository.fetchMineOne(id);
      if (mounted) {
        setState(() {
          _activeOrders = own.activeOrderCount;
          _unpaidOrders = own.unpaidOrderCount;
        });
      }
    } on ApiException {
      // Saving still reports a locked pickup time.
    }
  }

  // Active orders lock the pickup time; the vendor's other names feed the
  // same-item check. The server checks both again on save.
  Future<void> _loadForEdit(String id) async {
    final repository = context.read<ListingRepository>();
    await _loadOrders(id);
    if (widget.existing.isNotEmpty) return;
    try {
      final mine = await repository.fetchMine();
      if (!mounted) return;
      _names = [
        for (final listing in mine)
          if (listing.id != id) listing,
      ];
      _nameChanged();
    } on ApiException {
      // The server still refuses a same name.
    }
  }

  void _edited() => setState(() {});

  // Everything the vendor can change, so Save Changes can tell if anything did.
  String _snapshot() => [
    _title.text.trim(),
    _description.text.trim(),
    _category,
    _isHalal,
    double.tryParse(_originalPrice.text.trim()) ?? _originalPrice.text,
    double.tryParse(_discountedPrice.text.trim()) ?? _discountedPrice.text,
    int.tryParse(_stock.text.trim()) ?? _stock.text,
    _day.name,
    _minutes(_start),
    _minutes(_end),
    (_allergens.toList()..sort()).join(','),
    [
      for (final item in ListingValidators.splitOtherAllergens(
        _otherAllergens.text,
      ))
        item.toLowerCase(),
    ].join(','),
  ].join('\n');

  static int _minutes(TimeOfDay time) => time.hour * 60 + time.minute;

  bool get _detailsChanged => _snapshot() != _initial;

  bool get _repeatChanged => _isEditing
      ? _repeat.on != (widget.editing!.repeat != null) ||
            _repeat.changedFrom(widget.editing!.repeat) ||
            (_repeat.on && !_repeat.isValid)
      : _repeat.on;

  bool get _dirty =>
      _restored || _detailsChanged || _photo.isChange || _repeatChanged;

  bool get _windowLocked => _isEditing && _activeOrders > 0;

  bool get _halalChanged => _isEditing && _isHalal != widget.editing!.isHalal;

  bool get _allergensChanged {
    final editing = widget.editing;
    if (editing == null) return false;
    final before = {
      ...editing.allergens,
      for (final item in editing.otherAllergens) item.toLowerCase(),
    };
    final now = {
      ..._allergens,
      for (final item in ListingValidators.splitOtherAllergens(
        _otherAllergens.text,
      ))
        item.toLowerCase(),
    };
    return before.length != now.length || !before.containsAll(now);
  }

  static String? _editStockError(String? value) {
    final amount = int.tryParse(value?.trim() ?? '');
    return amount == null || amount < 0 || amount > 999
        ? 'Enter a whole number from 0 to 999.'
        : null;
  }

  Listing? _shownSameName;

  void _nameChanged() {
    final match = _sameNameListing();
    if (match?.id != _shownSameName?.id) setState(() => _shownSameName = match);
  }

  // Puts the name last so the sentence reads right for any item name.
  String _sameItemLine(Listing existing) {
    final listed = existing.isAvailableAt(widget.now());
    return 'You already have a listing for ${existing.title}, '
        '${listed ? "and it's active" : "but it's unlisted"}.';
  }

  String _sameItemAction(Listing existing) =>
      existing.canRelistAt(widget.now()) ? 'Relist It' : 'View Listing';

  // A short note under Item name while it matches one of the vendor's items.
  Widget _sameNameNote(Listing existing) => Padding(
    key: const ValueKey('same-item-note'),
    padding: const EdgeInsets.only(top: AppSpacing.sm),
    child: InfoBox(
      tone: InfoTone.warning,
      textAction: true,
      action: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: () => _openSameName(existing),
          child: Text(_sameItemAction(existing), textAlign: TextAlign.center),
        ),
      ),
      child: Text(_sameItemLine(existing)),
    ),
  );

  @override
  void dispose() {
    if (!_isEditing && _dirty && _auth?.status == AuthStatus.unauthenticated) {
      _keepDraft();
    }
    _title.dispose();
    _description.dispose();
    _originalPrice.dispose();
    _discountedPrice.dispose();
    _stock.dispose();
    _otherAllergens.dispose();
    _repeat.dispose();
    super.dispose();
  }

  DateTime _at(TimeOfDay time) {
    final day = PickupTimes.dateOf(_day, widget.now());
    return DateTime(day.year, day.month, day.day, time.hour, time.minute);
  }

  // An untouched window keeps its own dates.
  bool get _sameWindow {
    final editing = widget.editing;
    return editing != null &&
        _day == PickupTimes.dayOf(editing.pickupStart, widget.now()) &&
        _start == TimeOfDay.fromDateTime(editing.pickupStart) &&
        _end == TimeOfDay.fromDateTime(editing.pickupEnd);
  }

  String? get _pickupError {
    final now = widget.now();
    final editing = widget.editing;
    if (editing != null && _sameWindow) {
      return ListingValidators.pickup(
        editing.pickupStart,
        editing.pickupEnd,
        now,
      );
    }
    return ListingValidators.pickup(_at(_start), _at(_end), now);
  }

  void _chooseDay(PickupDay day) => setState(() {
    _day = day;
    _timeError = PickupTimes.startError(_at(_start), widget.now());
  });

  Future<void> _chooseTime({required bool isStart}) async {
    final picked = await widget.timePicker(context, isStart ? _start : _end);
    if (picked == null || !mounted) return;

    final now = widget.now();
    final chosen = _at(picked);
    setState(() {
      if (isStart) {
        _timeError = PickupTimes.startError(chosen, now);
        if (_timeError != null) return;
        _start = picked;
        if (!_at(_end).isAfter(chosen)) {
          _end = TimeOfDay.fromDateTime(PickupTimes.defaultEnd(chosen));
        }
        _timeError = _pickupError;
      } else {
        _timeError = PickupTimes.endError(chosen, _at(_start), now);
        if (_timeError == null) _end = picked;
      }
    });
  }

  Future<void> _suggestAllergens() async {
    final titleValid = _titleField.currentState?.validate() ?? true;
    final descriptionValid = _descriptionField.currentState?.validate() ?? true;
    final invalid =
        ListingValidators.title(_title.text) ??
        ListingValidators.description(_description.text);
    if (invalid != null || !titleValid || !descriptionValid) {
      // The error shows under the field, which scrolls into view.
      setState(
        () => _aiError =
            'SaveSpoon AI reads the item name and description. '
            'Fix them first, then try again.',
      );
      _scrollTo(
        ListingValidators.title(_title.text) != null
            ? _titleKey
            : _descriptionKey,
      );
      return;
    }

    setState(() {
      _aiError = null;
      _isSuggesting = true;
    });
    try {
      final suggested = await context
          .read<ListingRepository>()
          .suggestAllergens(
            title: _title.text.trim(),
            description: _description.text.trim(),
          );
      if (!mounted) return;
      setState(() {
        _allergens
          ..clear()
          ..addAll(suggested.allergens);
        _otherAllergens.text = suggested.otherAllergens.join(', ');
        _usedAi = true;
        _aiFoundNothing =
            suggested.allergens.isEmpty && suggested.otherAllergens.isEmpty;
        _allergensConfirmed = false;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _aiError = e.message);
    } finally {
      if (mounted) setState(() => _isSuggesting = false);
    }
  }

  static String _nameKey(String name) =>
      name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  Listing? _sameNameListing() {
    final key = _nameKey(_title.text);
    for (final listing in _names) {
      if (_nameKey(listing.title) == key) return listing;
    }
    return null;
  }

  // Opens the existing listing over the form. A finished relist closes the
  // form too; otherwise the vendor comes back to what they typed.
  Future<void> _openSameName(Listing existing) async {
    if (!existing.canRelistAt(widget.now())) {
      await widget.onOpenExisting(context, existing);
      return;
    }
    final relisted = await widget.onRelistExisting(context, existing);
    if (relisted != null && mounted && !_isEditing) context.pop(relisted);
  }

  // Same names aren't allowed, so the only ways on are the existing listing
  // (true) or Cancel (false), which leaves this form. Null: popup dismissed.
  Future<bool?> _askAboutSameName(Listing existing) async {
    final action = _sameItemAction(existing);
    final open = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        titlePadding: dialogTitlePadding(context),
        contentPadding: dialogContentPadding(context),
        title: const Text('Same Item Found'),
        // The button carries the next step, so the text is just the fact.
        content: ScrollEdgeFade(
          child: SingleChildScrollView(child: Text(_sameItemLine(existing))),
        ),
        actions: [
          ButtonPair(
            labels: ['Cancel', action],
            main: FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(action, textAlign: TextAlign.center),
            ),
            other: OutlinedButton(
              style: AppButtonStyles.danger(context),
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel', textAlign: TextAlign.center),
            ),
          ),
        ],
      ),
    );
    return open;
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    final formValid = _formKey.currentState!.validate();
    final complete =
        formValid &&
        _category != null &&
        _isHalal != null &&
        _pickupError == null &&
        _repeat.isValid &&
        (!_usedAi || _allergensConfirmed);
    setState(() {
      _submitted = true;
      _error = complete ? null : 'Check the highlighted fields.';
    });
    if (!complete) {
      _showFirstProblem();
      return;
    }

    final sameName = _sameNameListing();
    if (sameName != null) {
      setState(() => _error = null);
      final open = await _askAboutSameName(sameName);
      if (!mounted || open == null) return;
      if (open) {
        await _openSameName(sameName);
      } else if (!_isEditing) {
        // Cancel goes back to where the vendor came from; an edit keeps the form.
        context.pop();
      }
      return;
    }

    if (_isEditing) return _saveEdit();

    setState(() => _isSaving = true);
    try {
      final listing = await context.read<ListingRepository>().create(
        title: _title.text.trim(),
        description: _description.text.trim(),
        category: _category!,
        isHalal: _isHalal!,
        originalPrice: double.parse(_originalPrice.text.trim()),
        discountedPrice: double.parse(_discountedPrice.text.trim()),
        quantityAvailable: int.parse(_stock.text.trim()),
        pickupStart: _at(_start),
        pickupEnd: _at(_end),
        allergens: _allergens.toList(),
        otherAllergens: ListingValidators.splitOtherAllergens(
          _otherAllergens.text,
        ),
        repeat: _repeat.value,
      );
      final withPhoto = await _savePhotoAfter(listing);
      if (mounted) context.pop(withPhoto);
    } on ApiException catch (e) {
      _saveFailed(e);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  // Saved on its own after the details, so a refused repeat leaves them saved.
  Future<Listing> _saveRepeatAfter(Listing listing) async {
    if (!_repeatChanged) return listing;
    return context.read<ListingRepository>().setRepeat(
      listing.id,
      _repeat.value,
    );
  }

  Future<Listing> _applyPhoto(Listing listing) {
    final repository = context.read<ListingRepository>();
    final fresh = _photo.fresh;
    if (fresh != null) {
      return repository.setPhoto(
        listing.id,
        bytes: fresh.bytes,
        filename: fresh.filename,
        crop: _photo.crop!,
      );
    }
    if (_photo.removed) return repository.removePhoto(listing.id);
    return repository.reframePhoto(listing.id, _photo.crop!);
  }

  // Once the listing itself is saved; a failed photo leaves the listing saved.
  Future<Listing> _savePhotoAfter(Listing listing) async {
    if (!_photo.isChange) return listing;
    try {
      return await _applyPhoto(listing);
    } on ApiException catch (e) {
      _photoNotSaved(
        _byServer(e)
            ? "${listing.title} saved, but our server couldn't upload the "
                  'photo. Please re-add it from Edit Listing later.'
            : "${listing.title} saved, but the photo wasn't. ${e.message}",
      );
      return listing;
    }
  }

  // Server or connection trouble, as opposed to a refused file or the daily limit.
  static bool _byServer(ApiException e) =>
      e.statusCode == null || e.statusCode! >= 500;

  // Shown over the page the form returns to.
  void _photoNotSaved(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const ValueKey('photo-not-saved'),
          duration: const Duration(seconds: 6),
          content: Text(text),
        ),
      );
  }

  // Only the photo changed, so the listing details aren't sent again.
  Future<void> _savePhotoOnly() async {
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final listing = await _applyPhoto(widget.editing!);
      if (mounted) context.pop(listing);
    } on ApiException catch (e) {
      // Nothing else changed, so the form closes with nothing saved but this note.
      _photoNotSaved(
        _byServer(e)
            ? "Our server couldn't upload the photo. Please try again later "
                  'from Edit Listing.'
            : "The photo wasn't saved. ${e.message}",
      );
      if (mounted) context.pop();
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _saveEdit() async {
    if (!_detailsChanged && !_repeatChanged) return _savePhotoOnly();
    if (!_detailsChanged) return _saveRepeatOnly();
    final editing = widget.editing!;
    // An untouched window is sent exactly as it was, so it doesn't count as moved.
    final sameWindow = _sameWindow;
    final stock = int.parse(_stock.text.trim());
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final listing = await context.read<ListingRepository>().update(
        id: editing.id,
        title: _title.text.trim(),
        description: _description.text.trim(),
        category: _category!,
        isHalal: _isHalal!,
        originalPrice: double.parse(_originalPrice.text.trim()),
        discountedPrice: double.parse(_discountedPrice.text.trim()),
        quantityAvailable: stock,
        expectedQuantity: _expectedStock,
        pickupStart: sameWindow ? editing.pickupStart : _at(_start),
        pickupEnd: sameWindow ? editing.pickupEnd : _at(_end),
        allergens: _allergens.toList(),
        otherAllergens: ListingValidators.splitOtherAllergens(
          _otherAllergens.text,
        ),
      );
      if (!mounted) return;
      final withRepeat = await _saveRepeatAfter(listing);
      final withPhoto = await _savePhotoAfter(withRepeat);
      if (mounted) context.pop(withPhoto);
    } on StockChangedException catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      final current = e.current.quantityAvailable;
      final setAnyway = await askAboutStockChange(
        context,
        message: e.message,
        current: current,
        wanted: stock,
      );
      if (!mounted) return;
      _expectedStock = current;
      if (setAnyway != true) _stock.text = '$current';
      await _saveEdit();
    } on ApiException catch (e) {
      if (!mounted) return;
      _saveFailed(e);
      setState(() {
        if (e.code == 'PICKUP_LOCKED') {
          _activeOrders = _activeOrders > 0 ? _activeOrders : 1;
          _day = PickupTimes.dayOf(editing.pickupStart, widget.now());
          _start = TimeOfDay.fromDateTime(editing.pickupStart);
          _end = TimeOfDay.fromDateTime(editing.pickupEnd);
        }
      });
      if (e.code == 'PICKUP_LOCKED') await _loadOrders(editing.id);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _saveRepeatOnly() async {
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      final listing = await _saveRepeatAfter(widget.editing!);
      final withPhoto = await _savePhotoAfter(listing);
      if (mounted) context.pop(withPhoto);
    } on ApiException catch (e) {
      _saveFailed(e);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  // An amber note for changes that customers who already ordered are told about.
  Widget _orderedNote() => const Padding(
    key: ValueKey('ordered-note'),
    padding: EdgeInsets.only(top: AppSpacing.sm),
    child: IconNote(
      icon: Icons.info_outline,
      color: AppColors.onWarning,
      text: 'Customers who ordered will be notified about this change.',
    ),
  );

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.sm),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );

  Widget _fieldError(String? message) {
    if (!_submitted || message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    );
  }

  // Scrolls to the first part of the form that needs fixing, with its error
  // under it.
  void _showFirstProblem() {
    final problem = [
      if (ListingValidators.title(_title.text) != null) _titleKey,
      if (ListingValidators.description(_description.text) != null)
        _descriptionKey,
      if (_category == null) _categoryKey,
      if (_isHalal == null) _halalKey,
      if (ListingValidators.originalPrice(_originalPrice.text) != null)
        _originalPriceKey,
      if (ListingValidators.discountedPrice(
            _discountedPrice.text,
            _originalPrice.text,
          ) !=
          null)
        _discountedPriceKey,
      if ((_isEditing
              ? _editStockError(_stock.text)
              : ListingValidators.stock(_stock.text)) !=
          null)
        _stockKey,
      if (_pickupError != null) _pickupKey,
      if (!_repeat.isValid) _repeatKey,
      if (ListingValidators.otherAllergens(_otherAllergens.text) != null ||
          (_usedAi && !_allergensConfirmed))
        _allergensKey,
    ].firstOrNull;
    if (problem != null) _scrollTo(problem);
  }

  void _scrollTo(GlobalKey key, {double alignment = 0.1}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = key.currentContext;
      if (target == null || !target.mounted) return;
      Scrollable.ensureVisible(
        target,
        alignment: alignment,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  // Leaving drops unsaved edits, so ask first.
  Future<bool> _mayLeave() async {
    if (!_dirty) return true;
    final discard = await confirmDiscardChanges(
      context,
      message: "Your changes to this listing won't be saved.",
    );
    return discard && mounted;
  }

  Future<void> _viewOrders() async {
    if (await _mayLeave() && mounted) {
      widget.onViewOrders!(context);
    }
  }

  Future<void> _back() async {
    if (await _mayLeave() && mounted) Navigator.of(context).pop();
  }

  Widget _timeField(String label, TimeOfDay time, {required bool isStart}) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      onTap: _windowLocked ? null : () => _chooseTime(isStart: isStart),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIconConstraints: BoxConstraints(
            minWidth: IconTextField.iconBox(context),
            minHeight: 48,
          ),
          prefixIcon: Icon(
            _windowLocked ? Icons.lock_outline : Icons.schedule,
            size: LargeText.icon(context, 24),
          ),
          enabled: !_windowLocked,
        ),
        child: Text(
          time.format(context),
          style: _windowLocked
              ? TextStyle(color: Theme.of(context).disabledColor)
              : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: AppSpacing.md);
    const sideGap = SizedBox(width: AppSpacing.sm);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit Listing' : 'Add a Listing'),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ScrollEdgeFade(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Back (app bar or phone) asks first while edits are unsaved.
                  PopScope<Object?>(
                    canPop: !_dirty || _isSaving,
                    onPopInvokedWithResult: (didPop, result) {
                      if (!didPop) _back();
                    },
                    child: const SizedBox.shrink(),
                  ),
                  if (_restored)
                    Padding(
                      key: const ValueKey('kept-draft-note'),
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: InfoBox(
                        tone: InfoTone.success,
                        textAction: true,
                        action: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: TextButton(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                            ),
                            onPressed: _clearRestored,
                            child: const Text(
                              'Start Over',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                        child: const Text(
                          'You were signed out before this was saved. What '
                          'you typed is back, so you can save it now.',
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Text(
                      'Photo (optional)',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  ListingPhotoField(
                    draft: _photo,
                    onChanged: (draft) => setState(() => _photo = draft),
                    saved: widget.editing,
                    category: _category,
                    enabled: !_isSaving,
                    photoPicker: widget.photoPicker,
                    sizer: widget.sizer,
                  ),
                  gap,
                  // Grows to more lines so a long name stays readable.
                  IconTextField(
                    key: _titleKey,
                    fieldKey: _titleField,
                    label: 'Item name',
                    icon: Icons.fastfood_outlined,
                    controller: _title,
                    validator: ListingValidators.title,
                    keyboardType: TextInputType.text,
                    minLines: 1,
                    maxLines: 3,
                    maxLength: ListingValidators.titleMax,
                  ),
                  if (_shownSameName case final existing?)
                    _sameNameNote(existing),
                  gap,
                  IconTextField(
                    key: _descriptionKey,
                    fieldKey: _descriptionField,
                    label: 'Description (optional)',
                    icon: Icons.notes_outlined,
                    controller: _description,
                    minLines: 3,
                    maxLines: 6,
                    maxLength: ListingValidators.descriptionMax,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    validator: ListingValidators.description,
                  ),
                  KeyedSubtree(key: _categoryKey, child: _heading('Category')),
                  CategoryPicker(
                    selected: _category,
                    onChanged: (value) => setState(() => _category = value),
                  ),
                  _fieldError(_category == null ? 'Choose a category.' : null),
                  KeyedSubtree(
                    key: _halalKey,
                    child: _heading('Is this food halal?'),
                  ),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: true, label: Text('Yes')),
                      ButtonSegment(value: false, label: Text('No')),
                    ],
                    selected: {?_isHalal},
                    emptySelectionAllowed: true,
                    showSelectedIcon: false,
                    onSelectionChanged: (values) => setState(
                      () => _isHalal = values.isEmpty ? null : values.first,
                    ),
                  ),
                  _fieldError(_isHalal == null ? 'Choose Yes or No.' : null),
                  if (_activeOrders > 0 && _halalChanged) _orderedNote(),
                  _heading('Price and Stock'),
                  IconTextField(
                    key: _originalPriceKey,
                    label: 'Original (RM)',
                    icon: Icons.sell_outlined,
                    controller: _originalPrice,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: ListingValidators.originalPrice,
                  ),
                  gap,
                  IconTextField(
                    key: _discountedPriceKey,
                    label: 'Price after discount (RM)',
                    icon: Icons.local_offer_outlined,
                    controller: _discountedPrice,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: (value) => ListingValidators.discountedPrice(
                      value,
                      _originalPrice.text,
                    ),
                  ),
                  gap,
                  IconTextField(
                    key: _stockKey,
                    label: 'Stock',
                    icon: Icons.inventory_2_outlined,
                    controller: _stock,
                    keyboardType: TextInputType.number,
                    validator: _isEditing
                        ? _editStockError
                        : ListingValidators.stock,
                  ),
                  KeyedSubtree(key: _pickupKey, child: _heading('Pickup Time')),
                  PickupDayChoice(
                    day: _day,
                    onChanged: _windowLocked ? null : _chooseDay,
                  ),
                  gap,
                  // Side by side while a time fits on one line in each,
                  // otherwise one under the other.
                  if (!IconTextField.pairFits(
                    context,
                    MediaQuery.sizeOf(context).width - AppSpacing.md * 2,
                    '12:30 PM',
                  )) ...[
                    _timeField('Start', _start, isStart: true),
                    gap,
                    _timeField('End', _end, isStart: false),
                  ] else
                    Row(
                      children: [
                        Expanded(
                          child: _timeField('Start', _start, isStart: true),
                        ),
                        sideGap,
                        Expanded(
                          child: _timeField('End', _end, isStart: false),
                        ),
                      ],
                    ),
                  if (_timeError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: Text(
                        _timeError!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    )
                  else
                    _fieldError(_pickupError),
                  if (_windowLocked)
                    ActiveOrdersNote(
                      key: const ValueKey('pickup-locked'),
                      count: _activeOrders,
                      unpaid: _unpaidOrders,
                      onViewOrders: widget.onViewOrders == null
                          ? null
                          : _viewOrders,
                    ),
                  const SizedBox(height: AppSpacing.sm),
                  RepeatSettings(
                    key: _repeatKey,
                    draft: _repeat,
                    fallbackStock: () => _stock.text,
                    enabled: !_isSaving,
                    showErrors: _submitted,
                    onChanged: () => setState(() {}),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  AllergenPicker(
                    key: _allergensKey,
                    selected: _allergens,
                    otherAllergens: _otherAllergens,
                    onToggled: (allergen) => setState(() {
                      if (!_allergens.remove(allergen)) {
                        _allergens.add(allergen);
                      }
                    }),
                    onSuggest: _suggestAllergens,
                    isSuggesting: _isSuggesting,
                    usedAi: _usedAi,
                    foundNothing:
                        _aiFoundNothing &&
                        _allergens.isEmpty &&
                        _otherAllergens.text.trim().isEmpty,
                    confirmed: _allergensConfirmed,
                    onConfirmed: (value) =>
                        setState(() => _allergensConfirmed = value),
                  ),
                  if (_aiError != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    ErrorText(_aiError),
                  ],
                  _fieldError(
                    _usedAi && !_allergensConfirmed
                        ? 'Tick the box to confirm the allergens.'
                        : null,
                  ),
                  if (_activeOrders > 0 && _allergensChanged) _orderedNote(),
                  const SizedBox(height: AppSpacing.lg),
                  Column(
                    key: _saveKey,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ErrorText(_error),
                      AppButton(
                        label: _isEditing ? 'Save Changes' : 'Save Listing',
                        isLoading: _isSaving,
                        onPressed: _isEditing && !_dirty ? null : _submit,
                      ),
                    ],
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
