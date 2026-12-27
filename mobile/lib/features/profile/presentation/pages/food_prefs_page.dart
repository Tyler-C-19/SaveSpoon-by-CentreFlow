import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/error_text.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../../core/widgets/option_grid.dart';
import '../../../auth/presentation/widgets/terms_links.dart';
import '../../../listings/domain/listing.dart';
import '../../../listings/presentation/widgets/filter_sheet.dart'
    show allergenNote;
import '../../data/profile_repository.dart';
import '../../domain/food_prefs.dart';
import '../widgets/profile_heading.dart';

const String foodPrefsNote =
    'Used only to pick food for you. Stalls never see them.';

// "Read our Privacy Policy", where only "Privacy Policy" is the link.
class PrivacyPolicyLink extends StatelessWidget {
  const PrivacyPolicyLink({super.key, required this.linkKey, this.style});

  final Key linkKey;
  final TextStyle? style;

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    if (await openWebPage(privacyUri)) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text(websiteFailed)));
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text('Read our ', style: style),
        TextButton(
          key: linkKey,
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(0, 40),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: style?.copyWith(fontWeight: FontWeight.w700),
          ),
          onPressed: () => _open(context),
          child: const Text('Privacy Policy'),
        ),
      ],
    );
  }
}

// Closes with a message once saved. Without [current] the page loads the
// saved preferences first.
class FoodPrefsPage extends StatefulWidget {
  const FoodPrefsPage({super.key, this.current});

  static const String doneMessage = 'Food preferences saved.';

  final FoodPrefs? current;

  @override
  State<FoodPrefsPage> createState() => _FoodPrefsPageState();
}

class _FoodPrefsPageState extends State<FoodPrefsPage> {
  late FoodPrefs? _saved = widget.current;
  late FoodPrefs? _draft = widget.current;
  bool _saving = false;
  String? _loadError;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (_saved == null) _load();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final profile = await context.read<ProfileRepository>().fetch();
      if (!mounted) return;
      setState(() => _saved = _draft = profile.foodPrefs);
    } on ApiException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
  }

  void _toggle(String allergen) {
    final draft = _draft!;
    final avoid = {...draft.avoid};
    if (!avoid.remove(allergen)) avoid.add(allergen);
    setState(
      () => _draft = FoodPrefs(
        halalOnly: draft.halalOnly,
        avoid: FoodPrefs.inListOrder(avoid),
      ),
    );
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    try {
      await context.read<ProfileRepository>().saveFoodPrefs(_draft!);
      navigator.pop(FoodPrefsPage.doneMessage);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.textMuted,
    );
    final draft = _draft;
    final loadError = _loadError;

    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: ListView(
          key: const ValueKey('food-prefs-page'),
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            const ProfileHeading(
              title: 'Food Preferences',
              caption: 'SaveSpoon AI uses these to pick food for you.',
            ),
            const SizedBox(height: AppSpacing.lg),
            if (loadError != null)
              LoadError(
                title: "Couldn't load your food preferences",
                message: loadError,
                onRetry: _load,
              )
            else if (draft == null)
              const Center(child: CircularProgressIndicator())
            else ...[
              SwitchListTile(
                key: const ValueKey('food-prefs-halal'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Halal Only'),
                subtitle: const Text('Only suggest halal food'),
                value: draft.halalOnly,
                onChanged: _saving
                    ? null
                    : (on) => setState(
                        () => _draft = FoodPrefs(
                          halalOnly: on,
                          avoid: draft.avoid,
                        ),
                      ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Allergens to Avoid',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              OptionGrid(
                columns: 3,
                children: [
                  for (final allergen in ListingOptions.allergens)
                    FilterChip(
                      key: ValueKey('food-prefs-avoid-$allergen'),
                      showCheckmark: false,
                      label: OptionLabel(allergenLabel(allergen)),
                      selected: draft.avoid.contains(allergen),
                      onSelected: _saving ? null : (_) => _toggle(allergen),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(allergenNote, style: muted),
              const SizedBox(height: AppSpacing.lg),
              _PrivacyNote(style: muted),
              const SizedBox(height: AppSpacing.lg),
              ErrorText(_error),
              AppButton(
                key: const ValueKey('food-prefs-save'),
                label: 'Save Preferences',
                isLoading: _saving,
                onPressed: draft == _saved ? null : _save,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote({required this.style});

  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 1),
          child: Icon(Icons.lock_outline, size: 16, color: AppColors.textMuted),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(foodPrefsNote, style: style),
              PrivacyPolicyLink(
                linkKey: const ValueKey('food-prefs-privacy'),
                style: style,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
