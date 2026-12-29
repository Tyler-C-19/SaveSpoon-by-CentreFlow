import 'package:flutter/material.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/error_text.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/sheet_heading.dart';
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
    // The settings scroll; Save stays pinned under them.
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: ScrollEdgeFade(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // At most 2 lines, so a long item name doesn't take
                        // half the sheet.
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: Semantics(
                            header: true,
                            child: Text(
                              'Repeat ${widget.listing.title}',
                              key: const ValueKey('repeat-sheet-heading'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: HeadingStyles.sheet(context),
                            ),
                          ),
                        ),
                        RepeatSettings(
                          draft: _draft,
                          fallbackStock: () =>
                              '${widget.listing.quantityAvailable + widget.listing.soldCount}',
                          enabled: !_saving,
                          showErrors: _submitted,
                          onChanged: () => setState(() {}),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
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
            ],
          ),
        ),
      ),
    );
  }
}
