import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/widgets/info_box.dart';
import '../../../../core/widgets/page_app_bar.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/close_after_save.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/error_text.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/first_line_icon.dart';
import '../../../../core/widgets/load_error.dart';
import '../../../../core/widgets/option_grid.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../../../core/widgets/switch_row.dart';
import '../../../auth/presentation/widgets/terms_links.dart';
import '../../../listings/domain/listing.dart';
import '../../../listings/presentation/widgets/filter_sheet.dart'
    show allergenNote;
import '../../data/profile_repository.dart';
import '../../domain/food_prefs.dart';

const String foodPrefsNote =
    'Used only to pick food for you. Stalls never see them.';

Future<void> openPrivacyPolicy(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  if (await openWebPage(privacyUri)) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(content: Text(websiteFailed)));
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

  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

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

  // The error pushes the button down, so the page follows it.
  void _showSave() {
    if (!_scroll.hasClients) return;
    final end = _scroll.position.maxScrollExtent;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(end);
    } else {
      _scroll.animateTo(
        end,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
      );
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
    try {
      await context.read<ProfileRepository>().saveFoodPrefs(_draft!);
      if (mounted) closeAfterSave(context, FoodPrefsPage.doneMessage);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
        WidgetsBinding.instance.addPostFrameCallback((_) => _showSave());
      }
    } finally {
      if (mounted) setState(() => _saving = false);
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

    const caption = _AiCaption();
    return Scaffold(
      appBar: pageAppBar(context, title: 'Food Preferences'),
      body: SafeArea(
        child: draft == null
            // Loading, or the load failed: centred under the caption.
            ? Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    caption,
                    // The error's Try Again stays in view; its words scroll
                    // above it when the room is short.
                    Expanded(
                      child: loadError == null
                          ? const Center(child: CircularProgressIndicator())
                          : StateArea(
                              padding: EdgeInsets.zero,
                              child: LoadError(
                                title: "Couldn't load your food preferences",
                                message: loadError,
                                onRetry: _load,
                              ),
                            ),
                    ),
                  ],
                ),
              )
            : ScrollEdgeFade(
                child: ListView(
                  key: const ValueKey('food-prefs-page'),
                  controller: _scroll,
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  children: [
                    caption,
                    const SizedBox(height: AppSpacing.lg),
                    SwitchRow(
                      switchKey: const ValueKey('food-prefs-halal'),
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
                    // Equal-width chips, 2 or 3 a row, so no allergen is cut
                    // off. The room for a chosen chip's tick is counted in.
                    OptionGrid(
                      labels: [
                        for (final allergen in ListingOptions.allergens)
                          '${AllergenChip.tickRoom}${allergenLabel(allergen)}',
                      ],
                      children: [
                        for (final allergen in ListingOptions.allergens)
                          AllergenChip(
                            chipKey: ValueKey('food-prefs-avoid-$allergen'),
                            label: allergenLabel(allergen),
                            selected: draft.avoid.contains(allergen),
                            onSelected: _saving
                                ? null
                                : () => _toggle(allergen),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    FoodPrefsNotes(
                      linkKey: const ValueKey('food-prefs-privacy'),
                      style: muted,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    ErrorText(_error),
                    AppButton(
                      key: const ValueKey('food-prefs-save'),
                      label: 'Save Preferences',
                      isLoading: _saving,
                      onPressed: draft == _saved ? null : _save,
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

// A chosen allergen shows a tick and a green border as well as its fill, so
// it is not told apart by colour alone.
class AllergenChip extends StatelessWidget {
  const AllergenChip({
    super.key,
    required this.chipKey,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  // Stands in for a chosen chip's tick when the chips' widths are measured.
  static const String tickRoom = 'MM';

  final Key chipKey;
  final String label;
  final bool selected;
  final VoidCallback? onSelected;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return FilterChip(
      key: chipKey,
      showCheckmark: false,
      selected: selected,
      side: selected ? BorderSide(color: primary, width: 1.5) : null,
      onSelected: onSelected == null ? null : (_) => onSelected!(),
      label: SizedBox(
        width: double.infinity,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (selected) ...[
              Icon(
                Icons.check,
                key: const ValueKey('allergen-tick'),
                size: LargeText.buttonIcon(context, 16),
                color: primary,
              ),
              SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
            ],
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// The two notes under the allergens, lined up on their icons: what the
// allergens are based on, and who sees the preferences (with the Privacy
// Policy link close under it).
class FoodPrefsNotes extends StatelessWidget {
  const FoodPrefsNotes({super.key, required this.linkKey, required this.style});

  final Key linkKey;
  final TextStyle? style;

  Widget _line(BuildContext context, IconData icon, Widget child) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      FirstLineIcon(icon, size: 16, color: AppColors.textMuted, style: style),
      SizedBox(width: LargeText.gap(context, AppSpacing.xs)),
      Expanded(child: child),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _line(context, Icons.info_outline, Text(allergenNote, style: style)),
        const SizedBox(height: AppSpacing.sm),
        _line(context, Icons.lock_outline, Text(foodPrefsNote, style: style)),
        // On its own line under the note: words alone, which lighten while
        // pressed. The spare room of the full-size tap area is below them.
        Padding(
          padding: EdgeInsetsDirectional.only(
            start:
                LargeText.icon(context, 16) +
                LargeText.gap(context, AppSpacing.xs) -
                AppSpacing.sm,
          ),
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: Semantics(
              container: true,
              button: true,
              label: 'Read Our Privacy Policy',
              onTap: () => openPrivacyPolicy(context),
              excludeSemantics: true,
              child: GestureDetector(
                key: linkKey,
                behavior: HitTestBehavior.opaque,
                onTap: () => openPrivacyPolicy(context),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Align(
                    widthFactor: 1,
                    heightFactor: 1,
                    alignment: AlignmentDirectional.topStart,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        minimumSize: Size.zero,
                        visualDensity: VisualDensity.standard,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => openPrivacyPolicy(context),
                      child: const Text('Read Our Privacy Policy'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// A green note with the sparkle: "SaveSpoon AI" uses these choices.
class _AiCaption extends StatelessWidget {
  const _AiCaption();

  @override
  Widget build(BuildContext context) {
    final green = Theme.of(context).colorScheme.primary;
    return InfoBox(
      icon: Icons.auto_awesome,
      tone: InfoTone.success,
      child: Text.rich(
        key: const ValueKey('food-prefs-ai-caption'),
        TextSpan(
          children: [
            TextSpan(
              text: 'SaveSpoon AI',
              style: TextStyle(color: green, fontWeight: FontWeight.w700),
            ),
            const TextSpan(text: ' uses these to pick food for you.'),
          ],
        ),
      ),
    );
  }
}
