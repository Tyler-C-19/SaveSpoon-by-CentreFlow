import 'package:flutter/material.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/error_text.dart';
import '../../data/listing_repository.dart';
import '../../domain/listing.dart';
import 'repeat_settings.dart';

// Returns the saved listing, or null if the sheet was closed without saving.
Future<Listing?> showRepeatSheet(
  BuildContext context, {
  required Listing listing,
  required ListingRepository repository,
}) => showModalBottomSheet<Listing>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => _RepeatSheet(listing: listing, repository: repository),
);

class _RepeatSheet extends StatefulWidget {
  const _RepeatSheet({required this.listing, required this.repository});

  final Listing listing;
  final ListingRepository repository;

  @override
  State<_RepeatSheet> createState() => _RepeatSheetState();
}

class _RepeatSheetState extends State<_RepeatSheet> {
  final _formKey = GlobalKey<FormState>();
  late final RepeatDraft _draft = RepeatDraft(widget.listing.repeat);
  bool _submitted = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final valid = _formKey.currentState!.validate() && _draft.isValid;
    setState(() {
      _submitted = true;
      _error = null;
    });
    if (!valid) return;
    if (!_draft.changedFrom(widget.listing.repeat)) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _saving = true);
    try {
      final saved = await widget.repository.setRepeat(
        widget.listing.id,
        _draft.value,
      );
      if (mounted) Navigator.of(context).pop(saved);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            0,
            AppSpacing.md,
            AppSpacing.md,
          ),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Repeat ${widget.listing.title}',
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.sm),
                RepeatSettings(
                  draft: _draft,
                  fallbackStock: () =>
                      '${widget.listing.quantityAvailable + widget.listing.soldCount}',
                  enabled: !_saving,
                  showErrors: _submitted,
                  onChanged: () => setState(() {}),
                ),
                const SizedBox(height: AppSpacing.md),
                ErrorText(_error),
                AppButton(
                  key: const ValueKey('save-repeat'),
                  label: 'Save',
                  isLoading: _saving,
                  onPressed: _save,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
