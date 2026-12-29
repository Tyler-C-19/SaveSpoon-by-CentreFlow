import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../../core/network/api_client.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/app_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../../../core/utils/large_text.dart';
import '../../../../core/widgets/error_text.dart';
import '../../../../core/widgets/info_box.dart';
import '../../../../core/widgets/scroll_edge_fade.dart';
import '../../domain/auth_validators.dart';
import '../providers/auth_provider.dart';
import '../widgets/brand_header.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.sheetRises = true});

  final bool sheetRises;

  static const Duration headerTime = Duration(milliseconds: 300);
  static const Key headerKey = Key('login-header');

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _submitKey = GlobalKey();
  Timer? _reveal;
  bool _keyboardOpen = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final open = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (open && !_keyboardOpen) {
      _reveal?.cancel();
      _reveal = Timer(
        _headerTime + const Duration(milliseconds: 50),
        _revealForm,
      );
    }
    _keyboardOpen = open;
  }

  @override
  void dispose() {
    _reveal?.cancel();
    super.dispose();
  }

  Duration get _headerTime => MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : LoginPage.headerTime;

  // Once the keyboard is up, bring the Log In button into view without
  // pushing the field being typed in off the top.
  Future<void> _revealForm() async {
    final submit = _submitKey.currentContext;
    if (!mounted || submit == null) return;
    await Scrollable.ensureVisible(
      submit,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      duration: _headerTime,
      curve: Curves.easeInOutCubic,
    );
    final focused = FocusManager.instance.primaryFocus?.context;
    if (!mounted || focused == null || !focused.mounted) return;
    await Scrollable.ensureVisible(
      focused,
      alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      duration: _headerTime,
      curve: Curves.easeInOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rise = widget.sheetRises && !MediaQuery.disableAnimationsOf(context);
    final fullHeader = BrandHeader.heightOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.brand,
        // The page is green behind the white sheet, so the bottom edge fades
        // into white painted over it rather than turning see-through.
        body: LayoutBuilder(
          builder: (context, constraints) => ScrollEdgeFade(
            start: false,
            color: AppColors.page,
            child: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(height: MediaQuery.paddingOf(context).top),
                      TweenAnimationBuilder<double>(
                        tween: Tween(end: _keyboardOpen ? 0 : fullHeader),
                        duration: _headerTime,
                        curve: Curves.easeInOutCubic,
                        builder: (context, height, _) => SizedBox(
                          key: LoginPage.headerKey,
                          height: height,
                          child: Center(
                            child: Opacity(
                              opacity: (height / fullHeader).clamp(0.0, 1.0),
                              child: BrandHeader.logo(size: height),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: TweenAnimationBuilder<Offset>(
                          tween: Tween(
                            begin: Offset(0, rise ? 1 : 0),
                            end: Offset.zero,
                          ),
                          duration: const Duration(milliseconds: 600),
                          curve: Curves.easeOutCubic,
                          builder: (context, offset, child) =>
                              FractionalTranslation(
                                translation: offset,
                                child: child,
                              ),
                          // Dark status bar icons while the sheet is under them.
                          child: AnnotatedRegion<SystemUiOverlayStyle>(
                            value: SystemUiOverlayStyle.dark,
                            child: LoginSheet(submitKey: _submitKey),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class LoginSheet extends StatefulWidget {
  const LoginSheet({super.key, this.submitKey});

  final Key? submitKey;

  @override
  State<LoginSheet> createState() => _LoginSheetState();
}

class _LoginSheetState extends State<LoginSheet> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _isLoading = false;
  bool _isGoogleLoading = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    final message = context.read<AuthProvider>().signedOutMessage;
    if (message == AuthProvider.sessionEndedMessage) {
      _notice = message;
    } else {
      _error = message;
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    context.read<AuthProvider>().clearSignedOutMessage();
    setState(() {
      _isLoading = true;
      _error = null;
      _notice = null;
    });

    final email = _email.text.trim();
    try {
      await context.read<AuthProvider>().login(email, _password.text);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'EMAIL_NOT_VERIFIED') {
        context.push(AppRoutes.verifyEmail, extra: email);
      } else {
        setState(() => _error = e.message);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    context.read<AuthProvider>().clearSignedOutMessage();
    setState(() {
      _isGoogleLoading = true;
      _error = null;
      _notice = null;
    });
    try {
      final profile = await context.read<AuthProvider>().signInWithGoogle();
      if (profile != null && mounted) {
        context.push(AppRoutes.completeGoogle, extra: profile);
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _isGoogleLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        MediaQuery.sizeOf(context).height < BrandHeader.shortScreen
            ? AppSpacing.lg
            : AppSpacing.xl,
        AppSpacing.lg,
        AppSpacing.lg + bottomPadding,
      ),
      decoration: const BoxDecoration(
        color: AppColors.page,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Welcome Back', style: theme.textTheme.headlineMedium),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Log in to start saving food.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Form(
            key: _formKey,
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppTextField(
                    label: 'Email',
                    icon: Icons.mail_outline,
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    validator: AuthValidators.email,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  AppTextField(
                    label: 'Password',
                    icon: Icons.lock_outline,
                    controller: _password,
                    isPassword: true,
                    autofillHints: const [AutofillHints.password],
                    textInputAction: TextInputAction.done,
                    validator: (value) =>
                        AuthValidators.required(value, 'Enter your password.'),
                  ),
                ],
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () => context.push(AppRoutes.forgotPassword),
              child: const Text(
                'Forgot Password?',
                textAlign: TextAlign.center,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_notice case final notice?) _NoticeText(notice),
          ErrorText(_error),
          KeyedSubtree(
            key: widget.submitKey,
            child: AppButton(
              label: 'Log In',
              isLoading: _isLoading,
              onPressed: _submit,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          const _OrDivider(),
          const SizedBox(height: AppSpacing.md),
          OutlinedButton.icon(
            onPressed: _isGoogleLoading ? null : _signInWithGoogle,
            // The G glyph draws small inside its box, so it starts larger.
            icon: LargeText.buttonLead(
              context,
              Icon(Icons.g_mobiledata, size: LargeText.buttonIcon(context, 30)),
            ),
            label: Text(
              _isGoogleLoading ? 'Opening Google...' : 'Continue with Google',
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            onPressed: () => context.push(AppRoutes.register),
            icon: LargeText.buttonLead(context, const Icon(Icons.mail_outline)),
            label: const Text(
              'Sign Up with Email',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

// "Or continue with" between two lines. The words stay whole: when they
// won't fit on one line between lines of a useful length, the lines go and
// the words wrap between whole words.
class _OrDivider extends StatelessWidget {
  const _OrDivider();

  static const String label = 'Or continue with';
  static const double _shortestLine = 32;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: AppColors.textMuted);
    // The sheet's width, as the sheet sits in an IntrinsicHeight that can't
    // measure a LayoutBuilder.
    final room = MediaQuery.sizeOf(context).width - AppSpacing.lg * 2;
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final words = painter.width;
    painter.dispose();
    final text = Text(label, textAlign: TextAlign.center, style: style);
    if (words + AppSpacing.md * 2 + _shortestLine * 2 > room) {
      return Center(child: text);
    }
    return Row(
      children: [
        const Expanded(child: Divider()),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: text,
        ),
        const Expanded(child: Divider()),
      ],
    );
  }
}

// A calm note, such as why the user was signed out; not an error.
class _NoticeText extends StatelessWidget {
  const _NoticeText(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: InfoBox.text(
          message,
          key: const ValueKey('login-notice'),
          tone: InfoTone.success,
        ),
      ),
    );
  }
}
