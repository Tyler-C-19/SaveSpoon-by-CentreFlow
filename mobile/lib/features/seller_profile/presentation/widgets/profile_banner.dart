import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/error_text.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/sheet_heading.dart';
import '../../../listings/presentation/widgets/icon_text_field.dart';
import '../../../listings/presentation/widgets/size_fade.dart';
import '../../data/vendor_repository.dart';
import '../../domain/vendor_validators.dart';

// Asks a vendor with no stall description to add one, at the top of
// My Profile. Dismissing it hides it until the app is opened again.
class ProfileBanner extends StatefulWidget {
  const ProfileBanner({super.key, this.onSaved});

  // Runs after a description is saved from the banner.
  final VoidCallback? onSaved;

  @override
  State<ProfileBanner> createState() => _ProfileBannerState();
}

class _ProfileBannerState extends State<ProfileBanner> {
  // Per app run (one repository per run), so My Profile opening again
  // doesn't bring a dismissed banner back.
  static final Expando<bool> _dismissed = Expando();

  bool _visible = false;

  void _dismiss() {
    _dismissed[context.read<VendorRepository>()] = true;
    setState(() => _visible = false);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_dismissed[context.read<VendorRepository>()] == true) return;
    try {
      final description = await context
          .read<VendorRepository>()
          .fetchDescription();
      if (mounted) setState(() => _visible = description.trim().isEmpty);
    } on ApiException {
      if (mounted) setState(() => _visible = false);
    }
  }

  Future<void> _openForm() async {
    final saved = await showDescriptionSheet(context);
    if (saved && mounted) {
      setState(() => _visible = false);
      widget.onSaved?.call();
    }
  }

  // Grows in and fades up once the description is known to be empty, and
  // folds away the same way, instead of jumping the page.
  @override
  Widget build(BuildContext context) => SizeFadeSwitcher(
    child: _visible
        ? KeyedSubtree(
            key: const ValueKey('description-banner'),
            child: _banner(context),
          )
        : const SizedBox(
            key: ValueKey('description-banner-none'),
            width: double.infinity,
          ),
  );

  Widget _banner(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Material(
        key: const ValueKey('description-banner-box'),
        color: Theme.of(context).colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.md),
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          button: true,
          child: InkWell(
            key: const ValueKey('description-banner-add'),
            onTap: _openForm,
            child: Padding(
              padding: const EdgeInsets.only(left: AppSpacing.md),
              child: Row(
                children: [
                  Icon(Icons.edit_note, size: LargeText.icon(context, 24)),
                  SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
                  const Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: AppSpacing.xs),
                      child: Text(
                        'Add a description so customers know you better.',
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Dismiss',
                    icon: const Icon(Icons.close),
                    onPressed: _dismiss,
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

// The stall description on its own, above the page; true once saved.
Future<bool> showDescriptionSheet(BuildContext context) async {
  final repository = context.read<VendorRepository>();
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    showDragHandle: true,
    builder: (context) => _DescriptionSheet(repository: repository),
  );
  return saved == true;
}

class _DescriptionSheet extends StatefulWidget {
  const _DescriptionSheet({required this.repository});

  final VendorRepository repository;

  @override
  State<_DescriptionSheet> createState() => _DescriptionSheetState();
}

class _DescriptionSheetState extends State<_DescriptionSheet> {
  final _formKey = GlobalKey<FormState>();
  final _description = TextEditingController();
  bool _isLoading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Save waits for some words.
    _description.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  String? _validate(String? value) {
    if (value == null || value.trim().isEmpty) return 'Enter a description.';
    return VendorValidators.description(value);
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);
    try {
      await widget.repository.updateDescription(_description.text.trim());
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // The words scroll at large text; Save stays pinned under them.
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ScrollEdgeFade(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SheetHeading(
                        'Stall Description',
                        subtitle: 'What you cook and sell, in a line or two.',
                        padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      ),
                      IconTextField(
                        label: 'Description',
                        icon: Icons.notes_outlined,
                        controller: _description,
                        minLines: 3,
                        maxLines: 6,
                        maxLength: 500,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        validator: _validate,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            ErrorText(_error),
            AppButton(
              label: 'Save',
              isLoading: _isLoading,
              onPressed: _description.text.trim().isEmpty ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}
