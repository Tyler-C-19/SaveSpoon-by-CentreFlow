import 'package:flutter/material.dart';

import 'package:go_router/go_router.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/dialog_buttons.dart';
import '../../../../core/widgets/first_line_icon.dart';
import '../../../profile/presentation/widgets/dialog_body.dart';
import '../../../profile/presentation/widgets/profile_heading.dart';
import '../../../orders/presentation/widgets/order_card.dart' show LineIcon;
import '../../../../core/widgets/failure_snack_bar.dart';
import '../../../orders/presentation/widgets/fold_switcher.dart';
import '../../data/card_payments.dart';
import '../../domain/payment.dart';
import 'card_brand_mark.dart';
import 'info_bubble.dart';

const String cardsLoadFailed = "Couldn't load your saved cards.";
// Like the email field when the server is down.
const String cardsOfflineNote =
    "Saved cards can't be shown until the server can be reached.";
const String cardSavedMessage = 'Card saved.';
const String cardRemovedMessage = 'Card removed.';
const String cardRemoveFailed = "Couldn't remove the card.";
const String cardsGenericReason = 'Something went wrong. Try again.';
const String cardsNote =
    'Cards are kept by Stripe. SaveSpoon never sees your card number.';

// The Payment page's settings, for customers on a phone that can take cards:
// which method checkout starts on (Last used, Pay at Pickup or Card Payment)
// and the cards saved in Stripe, with Add Card and Remove.
class PaymentSettingsSection extends StatefulWidget {
  const PaymentSettingsSection({
    super.key,
    required this.payments,
    this.reloads = 0,
    this.showTitle = true,
  });

  final CardPayments payments;
  // Pull to refresh reloads the cards too.
  final int reloads;
  // The page has its own heading.
  final bool showTitle;

  @override
  State<PaymentSettingsSection> createState() => _PaymentSettingsSectionState();
}

class _PaymentSettingsSectionState extends State<PaymentSettingsSection> {
  // What was loaded last time shows at once.
  late List<SavedCard>? _cards = widget.payments.savedCards;
  String? _error;
  bool _adding = false;
  final Set<String> _removing = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(PaymentSettingsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloads != widget.reloads) _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final cards = await widget.payments.loadCards();
      if (mounted) setState(() => _cards = cards);
    } on ApiException catch (e) {
      // Cards already shown stay; only a first load says it failed. The
      // server's own words when it answered (e.g. card payments are off).
      // Only a server that couldn't be reached gets the offline note; an
      // unreadable reply or a bare "Not found." gets the plain failure.
      final offline =
          e.message == ServerMessages.unreachable ||
          e.message == ServerMessages.unavailable ||
          e.message == ServerMessages.timeout;
      final reason =
          e.statusCode == 404 || e.message == ServerMessages.unreadable
          ? cardsGenericReason
          : e.message;
      if (mounted && _cards == null) {
        setState(
          () => _error = offline
              ? cardsOfflineNote
              : failureText(cardsLoadFailed, reason),
        );
      }
    }
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _setDefault(DefaultMethod? method) async {
    if (method == null) return;
    await widget.payments.setDefault(method);
    if (mounted) setState(() {});
  }

  Future<void> _add() async {
    setState(() => _adding = true);
    try {
      final saved = await widget.payments.addCard();
      if (!mounted) return;
      if (saved) {
        _say(cardSavedMessage);
        await _load();
      }
    } on ApiException catch (e) {
      if (mounted) {
        showFailureSnackBar(
          context,
          what: "Couldn't add the card.",
          reason: e.message,
          onRetry: _add,
        );
      }
    } on CardSetupFailed catch (e) {
      if (mounted) {
        showFailureSnackBar(
          context,
          what: "Couldn't add the card.",
          reason: e.message,
          onRetry: _add,
        );
      }
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _remove(SavedCard card) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        titlePadding: dialogTitlePadding(context),
        contentPadding: dialogContentPadding(context),
        title: DialogTitle('Remove ${keepCardDigits(card.title)}?'),
        content: const DialogBody(
          child: Text(
            "It won't be offered at checkout any more. You can add it again "
            'any time.',
          ),
        ),
        actionsOverflowAlignment: OverflowBarAlignment.center,
        actions: [
          DialogButtons(
            mainFirst: [
              FilledButton(
                key: const ValueKey('confirm-remove-card'),
                style: AppButtonStyles.dangerFilled(context),
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Remove', textAlign: TextAlign.center),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Keep Card', textAlign: TextAlign.center),
              ),
            ],
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _removing.add(card.id));
    try {
      await widget.payments.repository.removeCard(card.id);
      if (!mounted) return;
      setState(() {
        _cards = [
          for (final other in _cards ?? const <SavedCard>[])
            if (other.id != card.id) other,
        ];
        widget.payments.savedCards = _cards;
      });
      _say(cardRemovedMessage);
    } on ApiException catch (e) {
      if (mounted) {
        showFailureSnackBar(
          context,
          what: cardRemoveFailed,
          reason: e.message,
          onRetry: () => _remove(card),
        );
      }
    } finally {
      if (mounted) setState(() => _removing.remove(card.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );
    final last = widget.payments.lastMethod.label;

    return Container(
      key: const ValueKey('payment-settings'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.md,
      ),
      decoration: BoxDecoration(
        color: AppColors.page,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.showTitle)
            SizedBox(
              height: 48,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Payment', style: theme.textTheme.titleMedium),
              ),
            )
          else
            const SizedBox(height: AppSpacing.sm),
          Text(
            'Default Payment Method',
            style: theme.textTheme.labelLarge?.copyWith(
              color: AppColors.textMuted,
            ),
          ),
          RadioGroup<DefaultMethod>(
            groupValue: widget.payments.defaultMethod,
            onChanged: _setDefault,
            // The tiles' own ink, above the box's background colour.
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                children: [
                  for (final method in DefaultMethod.values)
                    _MethodOption(
                      key: ValueKey('default-${method.value}'),
                      method: method,
                      selected: widget.payments.defaultMethod == method,
                      onTap: () => _setDefault(method),
                      subtitle: switch (method) {
                        DefaultMethod.lastUsed =>
                          'What you paid with last time ($last)',
                        DefaultMethod.payAtPickup => 'Pay when you collect',
                        DefaultMethod.card =>
                          'Where the stall takes it; otherwise Pay at Pickup',
                      },
                    ),
                ],
              ),
            ),
          ),
          const Divider(height: AppSpacing.lg),
          Row(
            children: [
              Flexible(
                child: Text(
                  'Saved Cards',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
              ),
              // The card brands' trademark credit, tucked in an (i).
              if (_cards?.any((card) => hasCardLogo(card.brand)) ?? false)
                InfoBubble(
                  key: const ValueKey('card-logo-credit'),
                  message: cardLogoCredit,
                  iconSize: LargeText.icon(context, 16),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          // The old rows fold away as the new ones fold in once the cards
          // arrive, so the box's height glides instead of jumping.
          ClipRect(
            child: FoldSwitcher(
              child: Column(
                key: ValueKey(_cardsState),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _cardRows(context),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const ValueKey('add-card'),
              // Waits until the cards could be loaded, like the email field.
              onPressed: _adding || _error != null ? null : _add,
              icon: _adding
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : LargeText.buttonLead(context, const Icon(Icons.add_card)),
              label: const Text('Add Card', textAlign: TextAlign.center),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LineIcon(
                Icons.lock_outline,
                base: 16,
                color: AppColors.textMuted,
                style: muted,
              ),
              SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
              Expanded(child: Text(cardsNote, style: muted)),
            ],
          ),
        ],
      ),
    );
  }

  // Which rows show, so the list only fades when that changes.
  String get _cardsState {
    final cards = _cards;
    if (_error != null) return 'error';
    if (cards == null) return 'loading';
    return [for (final card in cards) card.id].join(',');
  }

  List<Widget> _cardRows(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );
    final error = _error;
    final cards = _cards;
    if (error != null) {
      // One quiet row, the retry beside the note rather than
      // under it.
      return [
        Row(
          children: [
            Icon(
              error == cardsOfflineNote
                  ? Icons.power_off_outlined
                  : Icons.error_outline,
              size: LargeText.icon(context, 20),
              color: AppColors.textMuted,
            ),
            SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
            Expanded(
              child: Text(
                error,
                key: const ValueKey('cards-error'),
                style: muted,
              ),
            ),
            TextButton(
              key: const ValueKey('cards-retry'),
              style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
              onPressed: _load,
              child: const Text('Try Again', textAlign: TextAlign.center),
            ),
          ],
        ),
      ];
    }
    if (cards == null) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Center(
            child: SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
      ];
    }
    if (cards.isEmpty) {
      return [
        Text(
          'No saved cards yet. Add one here, or tick "Save this card" when '
          'you pay.',
          key: const ValueKey('no-saved-cards'),
          style: muted,
        ),
      ];
    }
    return [
      for (final card in cards)
        Padding(
          key: ValueKey('saved-card-${card.id}'),
          padding: const EdgeInsets.only(bottom: AppSpacing.xs),
          child: Row(
            children: [
              // The brand's logo, or the card icon, growing with the text.
              CardBrandMark(
                brand: card.brand,
                height: LargeText.icon(context, 32),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // The logo already names the brand.
                    Text(
                      hasCardLogo(card.brand)
                          ? '•••• ${card.last4}'
                          : card.title,
                      semanticsLabel: card.title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (card.expiry case final expiry?)
                      Text(expiry, style: muted),
                  ],
                ),
              ),
              _removing.contains(card.id)
                  ? const Padding(
                      padding: EdgeInsets.all(AppSpacing.sm + 2),
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      key: ValueKey('remove-card-${card.id}'),
                      tooltip: 'Remove card',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _remove(card),
                    ),
            ],
          ),
        ),
    ];
  }
}

// The Payment box on My Profile, laid out like Account
// Details: what checkout starts on and the saved cards, with the pencil
// opening the Payment page.
class PaymentSummarySection extends StatefulWidget {
  const PaymentSummarySection({
    super.key,
    required this.payments,
    this.reloads = 0,
  });

  final CardPayments payments;
  final int reloads;

  @override
  State<PaymentSummarySection> createState() => _PaymentSummarySectionState();
}

class _PaymentSummarySectionState extends State<PaymentSummarySection> {
  late List<SavedCard>? _cards = widget.payments.savedCards;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(PaymentSummarySection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reloads != widget.reloads) _load();
  }

  Future<void> _load() async {
    try {
      final cards = await widget.payments.loadCards();
      if (mounted) {
        setState(() {
          _cards = cards;
          _failed = false;
        });
      }
    } on ApiException {
      if (mounted && _cards == null) setState(() => _failed = true);
    }
  }

  Future<void> _open() async {
    await context.push<void>(AppRoutes.customerProfilePayment);
    if (!mounted) return;
    setState(() {});
    await _load();
  }

  String get _startsOn {
    final method = widget.payments.defaultMethod;
    return method == DefaultMethod.lastUsed
        ? '${method.label} (${widget.payments.lastMethod.label})'
        : method.label;
  }

  String get _cardsText {
    final cards = _cards;
    if (_failed) return "Can't load right now";
    if (cards == null) return 'Loading…';
    if (cards.isEmpty) return 'None yet';
    final more = cards.length - 1;
    return more == 0 ? cards.first.title : '${cards.first.title} +$more more';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    Widget row(Key key, IconData icon, String label, String value) => Padding(
      key: key,
      padding: const EdgeInsets.only(
        right: AppSpacing.sm,
        bottom: AppSpacing.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TwoLineIcon(
            icon,
            color: AppColors.textMuted,
            titleStyle: theme.textTheme.bodySmall,
          ),
          SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppColors.textMuted,
                  ),
                ),
                // "Loading…" fades into the cards.
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.centerLeft,
                    children: [...previous, ?current],
                  ),
                  child: Text(value, key: ValueKey(value)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return Container(
      key: const ValueKey('payment-summary'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: AppColors.page,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Expanded(child: SectionTitle('Payment')),
              IconButton(
                key: const ValueKey('edit-payment'),
                tooltip: 'Edit payment settings',
                icon: const Icon(Icons.edit_outlined),
                onPressed: _open,
              ),
            ],
          ),
          row(
            const ValueKey('payment-summary-starts'),
            Icons.payments_outlined,
            'Default Payment Method',
            _startsOn,
          ),
          row(
            const ValueKey('payment-summary-cards'),
            Icons.credit_card,
            'Saved Cards',
            _cardsText,
          ),
        ],
      ),
    );
  }
}

// One default-method choice: the radio (growing with the text) level with
// the title's first line, and the line under it starting under the title.
// The whole row is the tap target.
class _MethodOption extends StatelessWidget {
  const _MethodOption({
    super.key,
    required this.method,
    required this.selected,
    required this.onTap,
    required this.subtitle,
  });

  final DefaultMethod method;
  final bool selected;
  final VoidCallback onTap;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scale = LargeText.iconScale(context);
    final radio = 40 * scale;
    final line = FirstLineIcon.lineHeight(context, textTheme.bodyLarge);
    final row = line > radio ? line : radio;
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: radio,
                  height: row,
                  child: Center(
                    child: Transform.scale(
                      scale: scale,
                      child: Radio<DefaultMethod>(value: method),
                    ),
                  ),
                ),
                SizedBox(width: LargeText.gap(context, AppSpacing.sm)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.only(
                          top: row > line ? (row - line) / 2 : 0,
                        ),
                        child: Text(method.label, style: textTheme.bodyLarge),
                      ),
                      Text(
                        subtitle,
                        style: textTheme.bodyMedium?.copyWith(
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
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
