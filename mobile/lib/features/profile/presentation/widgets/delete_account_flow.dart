import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/error_text.dart';
import '../../../../core/widgets/failure_snack_bar.dart';
import '../../../../core/widgets/info_box.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../data/profile_repository.dart';
import '../../domain/user_profile.dart';
import '../../../../core/widgets/dialog_buttons.dart';
import 'dialog_body.dart';
import 'profile_text_field.dart';

const String accountDeletedMessage = 'Your account has been deleted.';

// Checks for blocks, warns, asks again, confirms identity, then deletes and
// logs out.
Future<void> runDeleteAccountFlow(
  BuildContext context,
  UserProfile profile,
) async {
  final repository = context.read<ProfileRepository>();
  final auth = context.read<AuthProvider>();
  final messenger = ScaffoldMessenger.of(context);

  if (profile.hasPassword && profile.isLocked()) {
    await _showBlocked(
      context,
      'Account deletion is ${profile.lockMessage[0].toLowerCase()}'
      '${profile.lockMessage.substring(1)}',
      title: 'Too Many Wrong Tries',
    );
    return;
  }

  final AccountSummary summary;
  try {
    summary = await repository.summary();
  } on ApiException catch (e) {
    if (!context.mounted) return;
    showFailureSnackBar(
      context,
      what: "Couldn't check your account for deletion.",
      reason: e.message,
      onRetry: () {
        if (context.mounted) runDeleteAccountFlow(context, profile);
      },
    );
    return;
  }
  if (!context.mounted) return;

  final isVendor = profile.user.role == 'vendor';
  if (summary.blocksDeletionFor(isVendor: isVendor)) {
    await _showBlocked(context, summary.blockedMessageFor(isVendor: isVendor));
    return;
  }

  if (!await _confirmWarning(context, profile, summary)) return;
  if (!context.mounted) return;
  if (!await _confirmAgain(context)) return;
  if (!context.mounted) return;

  final deleted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ConfirmIdentityDialog(
      repository: repository,
      hasPassword: profile.hasPassword,
      isGoogleLinked: profile.isGoogleLinked,
    ),
  );
  if (deleted != true) return;

  messenger.showSnackBar(const SnackBar(content: Text(accountDeletedMessage)));
  await auth.logout();
}

Future<void> _showBlocked(
  BuildContext context,
  String message, {
  String title = "You Can't Delete Your Account Yet",
}) => showDialog(
  context: context,
  builder: (context) => AlertDialog(
    titlePadding: dialogTitlePadding(context),
    contentPadding: dialogContentPadding(context),
    title: DialogTitle(title),
    content: DialogBody(
      child: InfoBox.text(
        message,
        key: const ValueKey('delete-account-blocked'),
        icon: Icons.block_outlined,
        tone: InfoTone.warning,
      ),
    ),
    actions: [
      TextButton(
        style: TextButton.styleFrom(foregroundColor: AppColors.primaryOnTint)
            .merge(AppButtonStyles.popupText),
        onPressed: () => Navigator.pop(context),
        child: const Text('Got It', textAlign: TextAlign.center),
      ),
    ],
  ),
);

Future<bool> _confirmWarning(
  BuildContext context,
  UserProfile profile,
  AccountSummary summary,
) async {
  final isVendor = profile.user.role == 'vendor';
  final listings = summary.listingCount;
  final items = [
    'Your account and its details',
    if (isVendor) 'Your stall details',
    if (isVendor && listings > 0)
      'Your $listings listing${listings == 1 ? '' : 's'}',
    if (!isVendor) 'Your cart',
    if (profile.photoUrl != null) 'Your profile picture',
  ];
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      titlePadding: dialogTitlePadding(context),
      contentPadding: dialogContentPadding(context),
      title: const DialogTitle('Delete Your Account?'),
      content: DialogBody(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The warning first, so it is seen before Continue.
            InfoBox(
              icon: Icons.error_outline,
              tone: InfoTone.danger,
              child: const Text(
                "Deletion is permanent and can't be undone.",
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            const Text('This deletes:'),
            const SizedBox(height: AppSpacing.sm),
            for (final item in items)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('•  '),
                    Expanded(child: Text(item)),
                  ],
                ),
              ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Past orders are kept so sales records stay correct.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      actions: dialogActions(
        context,
        secondary: TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel', textAlign: TextAlign.center),
        ),
        primary: FilledButton(
          style: AppButtonStyles.dangerFilled(context),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Continue', textAlign: TextAlign.center),
        ),
      ),
    ),
  );
  return confirmed ?? false;
}

Future<bool> _confirmAgain(BuildContext context) async {
  final error = Theme.of(context).colorScheme.error;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      titlePadding: dialogTitlePadding(context),
      contentPadding: dialogContentPadding(context),
      iconPadding: const EdgeInsets.only(top: AppSpacing.lg),
      // Left out at large text, so the warning keeps the room.
      icon: LargeText.isLarge(context)
          ? null
          : Center(
              child: Container(
                key: const ValueKey('delete-account-mark'),
                width: 64,
                height: 64,
                decoration: BoxDecoration(color: error, shape: BoxShape.circle),
                // A triangle's weight sits low, so it looks centred a little up.
                padding: const EdgeInsets.only(bottom: 6),
                child: Icon(
                  Icons.warning_amber_rounded,
                  color: Theme.of(context).colorScheme.onError,
                  size: 36,
                ),
              ),
            ),
      title: const DialogTitle('Are You Sure?'),
      content: DialogBody(
        child: Text(
          'Your account will be permanently deleted. '
          "You won't be able to recover it.",
          style: TextStyle(color: error, fontWeight: FontWeight.w600),
        ),
      ),
      actions: dialogActions(
        context,
        secondary: TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Keep My Account', textAlign: TextAlign.center),
        ),
        primary: FilledButton(
          style: AppButtonStyles.dangerFilled(context),
          onPressed: () => Navigator.pop(context, true),
          child: const Text(
            'Yes, Delete Permanently',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    ),
  );
  return confirmed ?? false;
}

class _ConfirmIdentityDialog extends StatefulWidget {
  const _ConfirmIdentityDialog({
    required this.repository,
    required this.hasPassword,
    required this.isGoogleLinked,
  });

  final ProfileRepository repository;
  final bool hasPassword;
  final bool isGoogleLinked;

  @override
  State<_ConfirmIdentityDialog> createState() => _ConfirmIdentityDialogState();
}

class _ConfirmIdentityDialogState extends State<_ConfirmIdentityDialog> {
  // Long enough for the dialog to have shrunk above the keyboard.
  static const Duration _resizeTime = Duration(milliseconds: 150);

  final _input = TextEditingController();
  final _inputKey = GlobalKey();
  final _errorKey = GlobalKey();
  Timer? _showTimer;
  double _keyboard = 0;
  bool _isLoading = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    if (keyboard > _keyboard) _scrollTo(_inputKey);
    _keyboard = keyboard;
  }

  void _scrollTo(GlobalKey key) {
    _showTimer?.cancel();
    _showTimer = Timer(_resizeTime, () {
      final target = key.currentContext;
      if (target == null) return;
      Scrollable.ensureVisible(
        target,
        alignment: 0.5,
        duration: const Duration(milliseconds: 200),
      );
    });
  }

  @override
  void dispose() {
    _showTimer?.cancel();
    _input.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final text = widget.hasPassword ? _input.text : _input.text.trim();
    if (widget.hasPassword && text.isEmpty) {
      return setState(() => _error = 'Enter your password.');
    }
    if (!widget.hasPassword && text != 'DELETE') {
      return setState(() => _error = 'Type DELETE to confirm.');
    }

    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      await widget.repository.deleteAccount(
        password: widget.hasPassword ? text : null,
        confirm: widget.hasPassword ? null : text,
      );
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
        _scrollTo(_errorKey);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const title = DialogTitle('Confirm Deletion');
    final actions = dialogActions(
      context,
      secondary: TextButton(
        onPressed: _isLoading ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel', textAlign: TextAlign.center),
      ),
      primary: FilledButton(
        style: AppButtonStyles.dangerFilled(context),
        onPressed: _isLoading ? null : _delete,
        child: _isLoading
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('Delete Permanently', textAlign: TextAlign.center),
      ),
    );
    // With the keyboard open there is too little room to pin the title and
    // buttons, so they scroll with the box to type in.
    final allScrolls =
        LargeText.isLarge(context) ||
        MediaQuery.sizeOf(context).height < 580 * LargeText.scaleOf(context);
    final theme = Theme.of(context);
    final padding = dialogContentPadding(context);
    return AlertDialog(
      semanticLabel: allScrolls ? 'Confirm Deletion' : null,
      titlePadding: dialogTitlePadding(context),
      contentPadding: allScrolls
          ? padding.copyWith(top: AppSpacing.lg, bottom: AppSpacing.md)
          : padding,
      title: allScrolls ? null : title,
      actions: allScrolls ? null : actions,
      content: DialogBody(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (allScrolls) ...[
              DefaultTextStyle.merge(
                style:
                    theme.dialogTheme.titleTextStyle ??
                    theme.textTheme.headlineSmall,
                child: title,
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            Text(
              widget.hasPassword
                  ? 'Enter your password to delete your account.'
                  : 'Type DELETE to delete your account.',
            ),
            if (widget.hasPassword && widget.isGoogleLinked) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                'This is your SaveSpoon password, not your Google password. '
                'Forgot it? Log out and tap Forgot Password? on the log-in '
                'page.',
                key: const ValueKey('delete-account-google-hint'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.textMuted,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            ProfileTextField(
              key: _inputKey,
              width: DialogButtons.dialogRow(context),
              label: widget.hasPassword ? 'Password' : 'Type DELETE',
              icon: widget.hasPassword
                  ? Icons.lock_outline
                  : Icons.delete_outline,
              controller: _input,
              isPassword: widget.hasPassword,
              textInputAction: TextInputAction.done,
            ),
            const SizedBox(height: AppSpacing.md),
            ErrorText(_error, key: _errorKey),
            if (allScrolls) ...actions,
          ],
        ),
      ),
    );
  }
}
