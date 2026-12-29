import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/presentation/auth_screens.dart';
import '../auth/data/auth_repository.dart';

class ProfileApi {
  ProfileApi(this.dio, this.getToken);
  final Dio dio;
  final Future<String?> Function() getToken;
  Future<Map<String, dynamic>> request(
    String method, [
    Map<String, dynamic>? data,
  ]) async {
    const base = String.fromEnvironment('API_BASE_URL');
    final uri = Uri.tryParse(base);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw StateError('A secure HTTPS API_BASE_URL is required.');
    }
    final token = await getToken();
    if (token == null) throw StateError('Session unavailable');
    final response = await dio.request<Map<String, dynamic>>(
      '$base/api/v1/profile/me',
      data: data,
      options: Options(
        method: method,
        headers: {'Authorization': 'Bearer $token'},
        sendTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
        followRedirects: false,
      ),
    );
    return Map<String, dynamic>.from(response.data!['profile'] as Map);
  }
}

final profileApiProvider = Provider<ProfileApi>(
  (ref) => ProfileApi(
    Dio(),
    () =>
        FirebaseAuth.instance.currentUser?.getIdToken(true) ??
        Future.value(null),
  ),
);

class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key, this.inShell = false});
  final bool inShell;
  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  final phone = TextEditingController();
  final form = GlobalKey<FormState>();
  bool busy = true;
  bool saving = false;
  String? error;
  String? success;
  Map<String, dynamic>? profile;
  @override
  void initState() {
    super.initState();
    Future.microtask(load);
  }

  @override
  void dispose() {
    phone.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (!mounted) return;
    setState(() {
      busy = true;
      error = null;
      success = null;
    });
    try {
      final result = await ref.read(profileApiProvider).request('POST', {});
      if (!mounted) return;
      setState(() {
        profile = result;
        final value = result['phoneE164'] as String?;
        phone.text = value != null && value.startsWith('+91')
            ? value.substring(3)
            : '';
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Could not connect to your profile. Check the secure server connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final digits = phone.text.replaceAll(RegExp(r'[\s-]'), '');
    final requestedPhone = digits.isEmpty ? null : '+91$digits';
    if (requestedPhone == profile?['phoneE164']) {
      final message = requestedPhone == null
          ? 'No phone number has been added yet.'
          : 'Phone number already saved.';
      setState(() {
        error = null;
        success = message;
      });
      showFeedback(message);
      return;
    }
    setState(() {
      busy = true;
      saving = true;
      error = null;
      success = null;
    });
    try {
      final result = await ref.read(profileApiProvider).request('PATCH', {
        'phoneE164': requestedPhone,
      });
      if (mounted) {
        setState(() {
          profile = result;
          success = digits.isEmpty
              ? 'Phone number removed from your profile.'
              : 'Phone number saved. It remains unverified.';
        });
        showFeedback(success!);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Unable to save your profile. Please try again.',
        );
        showFeedback(error!);
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          saving = false;
        });
      }
    }
  }

  void showFeedback(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Your profile'),
      actions: [
        TextButton(
          onPressed: () async {
            try {
              await ref.read(authRepositoryProvider).logout();
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Unable to sign out.')),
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
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    widget.inShell
                        ? 'Your account details'
                        : 'Complete your profile',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Add an optional Indian mobile number. It will remain unverified until phone verification is available.',
                  ),
                  const SizedBox(height: 24),
                  if (profile != null) ...[
                    TextFormField(
                      controller: phone,
                      enabled: !busy,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Mobile number',
                        prefixText: 'India +91  ',
                        helperText: 'Phone status: unverified',
                      ),
                      validator: validateIndianPhone,
                      onChanged: (_) {
                        if (success != null || error != null) {
                          setState(() {
                            success = null;
                            error = null;
                          });
                          ScaffoldMessenger.of(context).hideCurrentSnackBar();
                        }
                      },
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: busy ? null : save,
                      child: saving
                          ? const Text('Saving…')
                          : const Text('Save phone number'),
                    ),
                  ],
                  if (busy)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Center(
                        child: Semantics(
                          label: saving ? 'Saving profile' : 'Loading profile',
                          child: const CircularProgressIndicator(),
                        ),
                      ),
                    ),
                  if (success != null) ...[
                    const SizedBox(height: 16),
                    Semantics(liveRegion: true, child: Text(success!)),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 16),
                    Semantics(liveRegion: true, child: Text(error!)),
                    if (profile == null)
                      TextButton(
                        onPressed: busy ? null : load,
                        child: const Text('Retry'),
                      ),
                  ],
                  if (widget.inShell) ...[
                    const SizedBox(height: 24),
                    const GoogleLinkButton(),
                  ] else ...[
                    const SizedBox(height: 16),
                    FilledButton.tonal(
                      onPressed: busy ? null : () => context.go('/welcome'),
                      child: const Text('Continue'),
                    ),
                    TextButton(
                      onPressed: busy ? null : () => context.go('/welcome'),
                      child: const Text('Skip for now'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
