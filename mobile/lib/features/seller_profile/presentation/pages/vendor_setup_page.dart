import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/widgets/info_box.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/close_after_save.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/error_text.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/switch_row.dart';
import '../../../auth/domain/auth_validators.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../listings/presentation/widgets/discard_changes_dialog.dart';
import '../../../listings/presentation/widgets/icon_text_field.dart';
import '../../data/location_service.dart';
import '../../data/vendor_repository.dart';
import '../../domain/geo_point.dart';
import '../../domain/vendor_profile.dart';
import '../../domain/vendor_validators.dart';
import '../../domain/verification.dart';
import '../widgets/pickup_map.dart';
import '../widgets/place_search_field.dart';
import '../widgets/verification_card.dart';
import '../../../../core/utils/large_text.dart';

class VendorSetupPage extends StatefulWidget {
  const VendorSetupPage({
    super.key,
    this.mapBuilder = googlePickupMap,
    this.locationService,
    this.initial,
    this.confirmLocationChange,
  });

  final PickupMapBuilder mapBuilder;
  final LocationService? locationService;

  // Set when editing an existing profile.
  final VendorProfile? initial;

  // Asked before a changed pin or address is saved. Returns false to cancel.
  final Future<bool> Function(BuildContext context)? confirmLocationChange;

  @override
  State<VendorSetupPage> createState() => _VendorSetupPageState();
}

class _VendorSetupPageState extends State<VendorSetupPage> {
  static const double _mapHeight = 280;

  final _formKey = GlobalKey<FormState>();
  final _businessName = TextEditingController();
  late final TextEditingController _phone;
  final _description = TextEditingController();
  final _address = TextEditingController();
  final _addressField = GlobalKey<PlaceSearchFieldState>();
  late final LocationService _location =
      widget.locationService ?? DeviceLocationService();

  GeoPoint _mapTarget = GeoPoint.utmSkudai;
  GeoPoint? _pin;
  String? _placeId;
  bool _acceptsCard = false;
  bool _isLoading = false;
  bool _isConfirming = false;
  bool _isLocating = false;
  String? _locationError;
  String? _error;
  int _addressRequest = 0;

  bool get _isEditing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _phone = TextEditingController(
      text: initial?.phone ?? context.read<AuthProvider>().user?.phone ?? '',
    );
    if (initial != null) {
      _businessName.text = initial.businessName;
      _description.text = initial.description;
      _address.text = initial.address;
      _mapTarget = initial.pin;
      _pin = initial.pin;
      _placeId = initial.placeId;
      _acceptsCard = initial.acceptsCard;
      for (final field in [_businessName, _phone, _description, _address]) {
        field.addListener(_onEdited);
      }
    }
  }

  void _onEdited() => setState(() {});

  // Save Changes stays off until something differs from the saved profile.
  bool get _hasChanges {
    final initial = widget.initial;
    if (initial == null) return true;
    return _businessName.text.trim() != initial.businessName ||
        _phone.text.trim() != initial.phone ||
        _description.text.trim() != initial.description ||
        _address.text.trim() != initial.address ||
        _pin != initial.pin ||
        _placeId != initial.placeId ||
        _acceptsCard != initial.acceptsCard;
  }

  @override
  void dispose() {
    _businessName.dispose();
    _phone.dispose();
    _description.dispose();
    _address.dispose();
    super.dispose();
  }

  static const String _noAddressMessage =
      "Couldn't find the address here. Type it in the box above.";

  // The keyboard only comes back when a box is tapped again (as on the map
  // page): placing the pin, a question or a finished search doesn't reopen it.
  void _hideKeyboard() => FocusManager.instance.primaryFocus?.unfocus();

  Future<void> _onMapTap(GeoPoint point) async {
    _hideKeyboard();
    final request = ++_addressRequest;
    setState(() {
      _pin = point;
      _placeId = null;
      _locationError = null;
    });
    final address = await _location.addressAt(point);
    if (!mounted || request != _addressRequest) return;
    if (address != null) {
      _addressField.currentState?.fill(address);
    } else {
      setState(() => _locationError = _noAddressMessage);
    }
  }

  Future<void> _useCurrentLocation() async {
    _hideKeyboard();
    _addressRequest++;
    setState(() {
      _isLocating = true;
      _locationError = null;
    });
    final found = await _location.currentLocation();
    final address = found == null ? null : await _location.addressAt(found);
    if (!mounted) return;
    if (address != null) _addressField.currentState?.fill(address);
    setState(() {
      _isLocating = false;
      if (found == null) {
        _locationError =
            "Couldn't get your location. Search or move the map instead.";
      } else {
        _mapTarget = found;
        _pin = found;
        _placeId = null;
        if (address == null) _locationError = _noAddressMessage;
      }
    });
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    final formValid = _formKey.currentState!.validate();
    if (_pin == null) {
      setState(() => _error = 'Set your pickup location to continue.');
    }
    if (!formValid || _pin == null) return;
    if (_isEditing) return _saveChanges();

    setState(() => _isLoading = true);
    final auth = context.read<AuthProvider>();
    try {
      await context.read<VendorRepository>().createProfile(
        businessName: _businessName.text.trim(),
        phone: _phone.text.trim(),
        address: _address.text.trim(),
        description: _description.text.trim(),
        pin: _pin!,
        placeId: _placeId,
      );
      await auth.markVendorProfileSaved();
    } on ApiException catch (e) {
      if (e.statusCode == 409) {
        await auth.markVendorProfileSaved();
      } else if (mounted) {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // The Verified badge vouches for these, so changing one sends the stall
  // back to be checked.
  bool _checkedDetailsChanged(VendorProfile initial) =>
      _businessName.text.trim() != initial.businessName ||
      _phone.text.trim() != initial.phone ||
      _address.text.trim() != initial.address.trim() ||
      _pin != initial.pin;

  Future<void> _saveChanges() async {
    _hideKeyboard();
    final initial = widget.initial!;
    final losesBadge =
        initial.verification == VerificationStatus.verified &&
        _checkedDetailsChanged(initial);
    if (losesBadge && !await confirmBadgeChange(context)) return;
    if (!mounted) return;
    final locationChanged =
        _pin != initial.pin || _address.text.trim() != initial.address.trim();
    final confirm = widget.confirmLocationChange;
    if (locationChanged && confirm != null) {
      setState(() => _isConfirming = true);
      final confirmed = await confirm(context);
      if (!mounted) return;
      setState(() => _isConfirming = false);
      if (!confirmed) return;
    }

    setState(() => _isLoading = true);
    try {
      final moved = await context.read<VendorRepository>().updateProfile(
        businessName: _businessName.text.trim(),
        phone: _phone.text.trim(),
        address: _address.text.trim(),
        description: _description.text.trim(),
        pin: _pin!,
        placeId: _placeId,
        acceptsCard: _acceptsCard,
      );
      if (!mounted) return;
      closeAfterSave(
        context,
        losesBadge
            ? 'Stall details updated. Your stall is waiting to be re-verified.'
            : !locationChanged
            ? 'Stall details updated.'
            : moved == 0
            ? 'Pickup location updated.'
            : 'Pickup location updated on $moved '
                  'listing${moved == 1 ? '' : 's'}.',
      );
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // Leaving Stall Details with unsaved edits asks first, like Edit Account
  // Details. Setting up a new stall has no back step, so it never asks.
  Future<void> _leave() async {
    _hideKeyboard();
    final navigator = Navigator.of(context);
    final discard = await confirmDiscardChanges(context);
    if (discard == true && mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    const gap = SizedBox(height: AppSpacing.md);

    return PopScope<String>(
      canPop: !_isEditing || !_hasChanges || _isLoading,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: _isEditing ? AppBar(title: const Text('Stall Details')) : null,
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ScrollEdgeFade(
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                children: [
                  if (!_isEditing) ...[
                    Text('Set Up Your Stall', style: textTheme.headlineMedium),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  InfoBox.text(
                    'Customers will see these details when ordering.',
                    key: const ValueKey('stall-details-note'),
                  ),
                  // Said before any edit, so the Confirm Change step is no surprise.
                  if (widget.initial?.verification ==
                      VerificationStatus.verified) ...[
                    const SizedBox(height: AppSpacing.md),
                    const BadgeReviewNote(),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  // Long values wrap onto more lines rather than hide their end.
                  IconTextField(
                    label: 'Stall name',
                    icon: Icons.storefront_outlined,
                    controller: _businessName,
                    keyboardType: TextInputType.text,
                    minLines: 1,
                    maxLines: 3,
                    validator: (value) =>
                        VendorValidators.businessName(value) == null
                        ? null
                        : 'Stall name must be 2 to 80 characters.',
                  ),
                  gap,
                  IconTextField(
                    label: 'Contact number',
                    icon: Icons.phone_outlined,
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    // One line, drawn a little smaller if it must, never split.
                    fitOneLine: true,
                    validator: AuthValidators.phone,
                  ),
                  gap,
                  IconTextField(
                    label: 'Description (optional)',
                    icon: Icons.notes_outlined,
                    controller: _description,
                    minLines: 3,
                    maxLines: 8,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    validator: VendorValidators.description,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text('Pickup Location', style: textTheme.titleMedium),
                  gap,
                  PlaceSearchField(
                    key: _addressField,
                    controller: _address,
                    repository: context.read<VendorRepository>(),
                    onPlaceChosen: (location, placeId) => setState(() {
                      _mapTarget = location;
                      _pin = location;
                      _placeId = placeId;
                    }),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  OutlinedButton.icon(
                    onPressed: _isLocating ? null : _useCurrentLocation,
                    icon: _isLocating
                        ? SizedBox.square(
                            dimension: LargeText.buttonIcon(context),
                            child: const CircularProgressIndicator(
                              strokeWidth: 2,
                            ),
                          )
                        : LargeText.buttonLead(
                            context,
                            const Icon(Icons.my_location),
                          ),
                    label: Text(
                      _isLocating
                          ? 'Finding your location…'
                          : 'Use My Current Location',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  if (_locationError != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    ErrorText(_locationError),
                  ],
                  gap,
                  Text(
                    _pin == null
                        ? 'Type a pickup address or tap the map to set your pickup location.'
                        : 'Pin placed. Tap the map to move it.',
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    child: SizedBox(
                      height: _mapHeight,
                      child: widget.mapBuilder(
                        context,
                        _mapTarget,
                        _pin,
                        _onMapTap,
                      ),
                    ),
                  ),
                  if (_isEditing) ...[
                    const SizedBox(height: AppSpacing.lg),
                    _PaymentMethods(
                      acceptsCard: _acceptsCard,
                      onCardChanged: (value) =>
                          setState(() => _acceptsCard = value),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  ErrorText(_error),
                  AppButton(
                    label: _isEditing ? 'Save Changes' : 'Save and Continue',
                    // Not while the question itself is open on top.
                    isLoading:
                        _isLoading ||
                        (_isConfirming &&
                            (ModalRoute.isCurrentOf(context) ?? true)),
                    onPressed: _hasChanges ? _submit : null,
                  ),
                  if (!_isEditing) ...[
                    const SizedBox(height: AppSpacing.sm),
                    TextButton(
                      onPressed: context.read<AuthProvider>().logout,
                      child: const Text('Log Out', textAlign: TextAlign.center),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Business Profile's payment methods: Pay at Pickup is always on, and
// card payments in the app are the vendor's choice.
class _PaymentMethods extends StatelessWidget {
  const _PaymentMethods({
    required this.acceptsCard,
    required this.onCardChanged,
  });

  final bool acceptsCard;
  final ValueChanged<bool> onCardChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );
    return Column(
      key: const ValueKey('vendor-payment-methods'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Payment Methods', style: theme.textTheme.titleMedium),
        const SizedBox(height: AppSpacing.xs),
        Text(
          // Says it doesn't touch verification.
          'Turning Card Payment on or off does not affect your verification '
          'status. Payment methods on orders already placed do not change.',
          style: muted,
        ),
        SwitchRow(
          switchKey: const ValueKey('vendor-pay-at-pickup'),
          leading: const Icon(Icons.payments_outlined),
          title: const Text('Pay at Pickup'),
          subtitle: const Text('Always on. Customers pay at your stall.'),
          value: true,
          onChanged: null,
        ),
        SwitchRow(
          switchKey: const ValueKey('vendor-accepts-card'),
          leading: const Icon(Icons.credit_card),
          title: const Text('Card Payment'),
          subtitle: const Text(
            'Customers pay in the app. Cancelled orders are refunded '
            'automatically.',
          ),
          value: acceptsCard,
          onChanged: onCardChanged,
        ),
      ],
    );
  }
}
