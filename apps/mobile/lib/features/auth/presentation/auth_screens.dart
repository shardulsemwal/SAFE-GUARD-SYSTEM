import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../data/auth_repository.dart';

String? validateEmail(String? value) =>
    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value?.trim() ?? '')
    ? null
    : 'Enter a valid email address.';
String? validatePassword(String? value) =>
    (value?.length ?? 0) >= 8 ? null : 'Use at least 8 characters.';
String? validateName(String? value) =>
    (value?.trim().length ?? 0) >= 2 ? null : 'Enter your full name.';

// India is the only country currently supported. Normalize to E.164 when
// secure profile storage is implemented; this phase does not persist it.
String? validateIndianPhone(String? value) {
  final digits = (value ?? '').replaceAll(RegExp(r'[\s-]'), '');
  if (digits.isEmpty) return null;
  return RegExp(r'^[6-9][0-9]{9}$').hasMatch(digits)
      ? null
      : 'Enter a valid 10-digit Indian mobile number.';
}

class AuthPage extends ConsumerStatefulWidget {
  const AuthPage({super.key, required this.mode});
  final String mode;
  @override
  ConsumerState<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends ConsumerState<AuthPage> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController(),
      email = TextEditingController(),
      phone = TextEditingController(),
      password = TextEditingController(),
      confirm = TextEditingController();
  bool busy = false, obscure = true, obscureConfirm = true;
  String? message;
  @override
  void dispose() {
    name.dispose();
    email.dispose();
    phone.dispose();
    password.dispose();
    confirm.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final auth = ref.read(authRepositoryProvider);
      if (widget.mode == 'login') {
        await auth.login(email.text.trim(), password.text);
      }
      if (widget.mode == 'register') {
        await auth.register(name.text.trim(), email.text.trim(), password.text);
      }
      if (widget.mode == 'reset') {
        try {
          await auth.reset(email.text.trim());
        } on FirebaseAuthException catch (e) {
          if (e.code != 'user-not-found') rethrow;
        }
        if (mounted) {
          setState(
            () => message = 'If an account exists for this address, a reset email will be sent.',
          );
        }
      }
    } catch (e) {
      if (mounted) setState(() => message = authError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> googleSignIn() async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await ref.read(authRepositoryProvider).signInWithGoogle();
    } catch (e) {
      if (mounted) setState(() => message = authError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final register = widget.mode == 'register', reset = widget.mode == 'reset';
    final title = register
        ? 'Create your account'
        : reset
        ? 'Reset your password'
        : 'Welcome back';
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 24),
                    Icon(
                      Icons.health_and_safety_outlined,
                      size: 56,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'SAFEGUARD',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    const SizedBox(height: 32),
                    Text(
                      title,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      reset
                          ? 'Enter your email and we’ll help you regain access.'
                          : 'Your safety network starts with a secure account.',
                    ),
                    const SizedBox(height: 28),
                    if (register) ...[
                      TextFormField(
                        controller: name,
                        textCapitalization: TextCapitalization.words,
                        autofillHints: const [AutofillHints.name],
                        decoration: const InputDecoration(
                          labelText: 'Full name',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                        validator: validateName,
                      ),
                      const SizedBox(height: 16),
                    ],
                    TextFormField(
                      controller: email,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(
                        labelText: 'Email address',
                        prefixIcon: Icon(Icons.email_outlined),
                      ),
                      validator: validateEmail,
                    ),
                    if (register) ...[
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        initialValue: '+91',
                        decoration: const InputDecoration(
                          labelText: 'Country code',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: '+91',
                            child: Text('India (+91)'),
                          ),
                        ],
                        onChanged: (_) {},
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: phone,
                        keyboardType: TextInputType.phone,
                        autofillHints: const [
                          AutofillHints.telephoneNumberNational,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Mobile number (optional)',
                          helperText: 'Unverified; not saved in this version.',
                        ),
                        validator: validateIndianPhone,
                      ),
                    ],
                    if (!reset) ...[
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: password,
                        obscureText: obscure,
                        autofillHints: [
                          register
                              ? AutofillHints.newPassword
                              : AutofillHints.password,
                        ],
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            tooltip: obscure
                                ? 'Show password'
                                : 'Hide password',
                            onPressed: () => setState(() => obscure = !obscure),
                            icon: Icon(
                              obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: register
                            ? validatePassword
                            : (v) => (v == null || v.isEmpty)
                                  ? 'Enter your password.'
                                  : null,
                      ),
                    ],
                    if (register) ...[
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: confirm,
                        obscureText: obscureConfirm,
                        decoration: InputDecoration(
                          labelText: 'Confirm password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            tooltip: obscureConfirm
                                ? 'Show confirmation password'
                                : 'Hide confirmation password',
                            onPressed: () => setState(
                              () => obscureConfirm = !obscureConfirm,
                            ),
                            icon: Icon(
                              obscureConfirm
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: (v) => v != password.text
                            ? 'Passwords do not match.'
                            : null,
                      ),
                    ],
                    if (!register && !reset)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: busy ? null : () => context.go('/reset'),
                          child: const Text('Forgot password?'),
                        ),
                      ),
                    if (message != null) ...[
                      const SizedBox(height: 16),
                      Semantics(liveRegion: true, child: Text(message!)),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: busy ? null : submit,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          busy
                              ? 'Please wait…'
                              : register
                              ? 'Create account'
                              : reset
                              ? 'Send reset email'
                              : 'Sign in',
                        ),
                      ),
                    ),
                    if (!reset) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: busy ? null : googleSignIn,
                        icon: Image.asset(
                          'assets/google_signin_icon.png',
                          width: 32,
                          height: 32,
                          excludeFromSemantics: true,
                        ),
                        label: const Text('Continue with Google'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => context.go(
                              register || reset ? '/login' : '/register',
                            ),
                      child: Text(
                        register || reset
                            ? 'Back to sign in'
                            : 'Create an account',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class VerificationPage extends ConsumerStatefulWidget {
  const VerificationPage({super.key});
  @override
  ConsumerState<VerificationPage> createState() => _VerificationPageState();
}

class _VerificationPageState extends ConsumerState<VerificationPage> {
  bool busy = false;
  String? message;
  Future<void> action(
    Future<void> Function(AuthRepository) operation,
    String success, {
    bool refresh = false,
  }) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await operation(ref.read(authRepositoryProvider));
      if (refresh) ref.invalidate(authSessionProvider);
      if (mounted) setState(() => message = success);
    } catch (e) {
      if (mounted) setState(() => message = authError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.mark_email_unread_outlined,
                size: 64,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 24),
              Text(
                'Verify your email',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 12),
              const Text(
                'Open the verification link in your email, then return here.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                ref.watch(authSessionProvider).value?.email ?? '',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'Can’t find it? Check your Spam or Junk folder.',
                textAlign: TextAlign.center,
              ),
              if (message != null) ...[
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  child: Text(message!, textAlign: TextAlign.center),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: busy
                    ? null
                    : () => action(
                        (a) => a.refresh(),
                        'Not verified yet. Please check your email.',
                        refresh: true,
                      ),
                child: const Text('I’ve verified my email'),
              ),
              ListenableBuilder(
                listenable: ref.watch(verificationEmailCooldownProvider),
                builder: (context, _) {
                  final cooldown = ref.read(verificationEmailCooldownProvider);
                  return TextButton(
                    onPressed: busy || !cooldown.canSend
                        ? null
                        : () => action(
                            (a) => a.resend(),
                            'Verification email requested. Check your inbox and Spam or Junk folder.',
                          ),
                    child: Text(
                      cooldown.remainingSeconds > 0
                          ? 'Resend available in ${cooldown.remainingSeconds}s'
                          : 'Resend verification email',
                    ),
                  );
                },
              ),
              TextButton(
                onPressed: busy ? null : () => action((a) => a.logout(), ''),
                child: const Text('Sign out'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(
      title: const Text('SafeGuard'),
      actions: [
        TextButton(
          onPressed: () async {
            try {
              await ref.read(authRepositoryProvider).logout();
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Unable to sign out. Please try again.'),
                  ),
                );
              }
            }
          },
          child: const Text('Sign out'),
        ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.verified_user_outlined,
                size: 64,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 24),
              Text(
                'Welcome to SafeGuard',
                style: Theme.of(context).textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              const Text(
                'Your account is ready. Safety features are coming in a later phase.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: () => context.go('/dashboard'),
                child: const Text('Edit profile'),
              ),
              const GoogleLinkButton(),
            ],
          ),
        ),
      ),
    ),
  );
}

class GoogleLinkButton extends ConsumerStatefulWidget {
  const GoogleLinkButton({super.key});
  @override
  ConsumerState<GoogleLinkButton> createState() => _GoogleLinkButtonState();
}

class _GoogleLinkButtonState extends ConsumerState<GoogleLinkButton> {
  bool busy = false;

  Future<void> link() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Link Google account?'),
          content: const Text(
            'Link Google to your current SafeGuard account. Your existing profile stays with this account.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      if (approved != true || !mounted) return;
      await ref.read(authRepositoryProvider).linkGoogle();
      ref.invalidate(authSessionProvider);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Google account linked.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(authError(e))));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final linked = ref.watch(authSessionProvider).value?.googleLinked ?? false;
    if (linked) return const Text('Google account linked');
    return TextButton(
      onPressed: busy ? null : link,
      child: Text(busy ? 'Please wait…' : 'Link Google account'),
    );
  }
}
