import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../data/contacts_repository.dart';

class ContactsPage extends ConsumerStatefulWidget {
  const ContactsPage({super.key});
  @override
  ConsumerState<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends ConsumerState<ContactsPage> {
  List<ContactRecord> contacts = [];
  String? cursor, error;
  bool loading = true, busy = false, pending = false;
  @override
  void initState() {
    super.initState();
    Future.microtask(load);
  }

  Future<void> load({bool more = false}) async {
    if (!mounted || busy) return;
    setState(() {
      busy = true;
      if (!more) loading = true;
      error = null;
    });
    try {
      final repository = ref.read(contactsRepositoryProvider);
      final page = await repository.list(pageToken: more ? cursor : null);
      final hasPending = await repository.hasPending();
      if (!mounted) return;
      setState(() {
        contacts = more ? [...contacts, ...page.contacts] : page.contacts;
        cursor = page.nextPageToken;
        pending = hasPending;
      });
    } catch (e) {
      if (mounted) setState(() => error = contactError(e));
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          loading = false;
        });
      }
    }
  }

  Future<void> openForm([ContactRecord? contact]) async {
    final result = await context.push<bool>(
      contact == null ? '/contacts/new' : '/contacts/${contact.id}/edit',
      extra: contact,
    );
    if (!mounted) return;
    await load();
    if (!mounted || result == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result
              ? 'Contact saved. Another contact uses this phone number.'
              : 'Contact saved. Consent and email verification are pending.',
        ),
      ),
    );
  }

  Future<void> retry() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final shared = await ref.read(contactsRepositoryProvider).retryPending();
      if (!mounted) return;
      setState(() => busy = false);
      await load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              shared
                  ? 'Contact saved. Another contact uses this phone number.'
                  : 'Contact saved. Consent and email verification are pending.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = contactError(e);
          busy = false;
        });
      }
    }
  }

  Future<void> discard() async {
    if (busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard pending save?'),
        content: const Text(
          'The server may already have saved this contact. Check your list before adding it again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => busy = true);
    try {
      await ref.read(contactsRepositoryProvider).discardPending();
      if (mounted) {
        setState(() => busy = false);
        await load();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = contactError(e);
          busy = false;
        });
      }
    }
  }

  Future<void> remove(ContactRecord contact) async {
    if (busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete contact?'),
        content: Text('Remove ${contact.name} from your contacts?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref.read(contactsRepositoryProvider).delete(contact.id);
      if (!mounted) return;
      setState(() => busy = false);
      await load();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Contact deleted.')));
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = contactError(e);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF3F8F7),
    appBar: AppBar(
      title: const Text('Emergency contacts'),
      backgroundColor: const Color(0xFFF3F8F7),
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                'Your safety network',
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Saved contacts cannot receive alerts yet. Consent and email verification are not available in this version.',
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: busy ? null : () => openForm(),
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('Add contact'),
              ),
              if (pending) ...[
                const SizedBox(height: 20),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'A contact save is pending',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const Text(
                          'Retry safely using the original request, or discard the pending save.',
                        ),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton(
                              onPressed: busy ? null : retry,
                              child: const Text('Retry pending save'),
                            ),
                            TextButton(
                              onPressed: busy ? null : discard,
                              child: const Text('Discard pending save'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (loading)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (error != null) ...[
                const SizedBox(height: 16),
                Semantics(liveRegion: true, child: Text(error!)),
                TextButton(
                  onPressed: busy ? null : load,
                  child: const Text('Retry'),
                ),
              ],
              if (!loading && error == null && contacts.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Text(
                    'No contacts saved yet. Add a contact to get started.',
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final contact in contacts)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          contact.name,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        Text(contact.relationship),
                        Text(contact.email),
                        if (contact.phoneE164 != null) Text(contact.phoneE164!),
                        const SizedBox(height: 8),
                        Text(
                          'Consent: ${contact.consentStatus} · Email: ${contact.emailStatus}',
                        ),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton(
                              onPressed: busy ? null : () => openForm(contact),
                              child: const Text('Edit'),
                            ),
                            TextButton(
                              onPressed: busy ? null : () => remove(contact),
                              child: const Text('Delete'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              if (cursor != null)
                TextButton(
                  onPressed: busy ? null : () => load(more: true),
                  child: const Text('Load more'),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class ContactFormPage extends ConsumerStatefulWidget {
  const ContactFormPage({super.key, this.id, this.initial});
  final String? id;
  final ContactRecord? initial;
  @override
  ConsumerState<ContactFormPage> createState() => _ContactFormPageState();
}

class _ContactFormPageState extends ConsumerState<ContactFormPage> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController(),
      relationship = TextEditingController(),
      email = TextEditingController(),
      country = TextEditingController(text: '+91'),
      phone = TextEditingController();
  bool busy = false, loading = false, loadFailed = false;
  String? error;
  @override
  void initState() {
    super.initState();
    if (widget.initial != null) {
      fill(widget.initial!);
    } else if (widget.id != null) {
      loading = true;
      Future.microtask(load);
    }
  }

  void fill(ContactRecord contact) {
    name.text = contact.name;
    relationship.text = contact.relationship;
    email.text = contact.email;
    final p = contact.phoneE164;
    if (p != null) {
      country.text = '';
      phone.text = p;
    }
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      loadFailed = false;
      error = null;
    });
    try {
      final contact = await ref
          .read(contactsRepositoryProvider)
          .get(widget.id!);
      if (mounted) setState(() => fill(contact));
    } catch (e) {
      if (mounted) {
        setState(() {
          error = contactError(e);
          loadFailed = true;
        });
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void dispose() {
    name.dispose();
    relationship.dispose();
    email.dispose();
    country.dispose();
    phone.dispose();
    super.dispose();
  }

  String? get normalizedPhone {
    final value = phone.text.replaceAll(RegExp(r'[\s()-]'), '');
    if (value.isEmpty) return null;
    return value.startsWith('+') ? value : '${country.text.trim()}$value';
  }

  Future<void> save() async {
    if (busy || loading || loadFailed || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    final draft = ContactDraft(
      name: name.text,
      relationship: relationship.text,
      email: email.text,
      phoneE164: normalizedPhone,
    );
    try {
      final repo = ref.read(contactsRepositoryProvider);
      final shared = widget.id == null
          ? await repo.create(draft)
          : await repo.update(widget.id!, draft);
      if (mounted) {
        if (context.canPop()) {
          context.pop(shared);
        } else {
          context.go('/contacts');
        }
      }
    } catch (e) {
      if (mounted) setState(() => error = contactError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.id == null ? 'Add contact' : 'Edit contact'),
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Form(
            key: form,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Contact details are saved for later. Consent and email verification remain pending.',
                  ),
                  const SizedBox(height: 20),
                  TextFormField(
                    controller: name,
                    enabled: !busy && !loading,
                    decoration: const InputDecoration(labelText: 'Full name'),
                    validator: (v) =>
                        (v?.trim().isEmpty ?? true) || v!.trim().length > 100
                        ? 'Enter a name of up to 100 characters.'
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: relationship,
                    enabled: !busy && !loading,
                    decoration: const InputDecoration(
                      labelText: 'Relationship',
                    ),
                    validator: (v) =>
                        (v?.trim().isEmpty ?? true) || v!.trim().length > 100
                        ? 'Enter a relationship of up to 100 characters.'
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: email,
                    enabled: !busy && !loading,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'Email'),
                    validator: (v) =>
                        (v?.trim().length ?? 0) > 254 ||
                            !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                .hasMatch(v?.trim() ?? '')
                        ? 'Enter a valid email address.'
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: country,
                    enabled: !busy && !loading,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Country code',
                      helperText: 'Default: India +91',
                    ),
                    validator: (v) {
                      final digits = phone.text.replaceAll(
                        RegExp(r'[\s()-]'),
                        '',
                      );
                      return digits.isNotEmpty &&
                              !digits.startsWith('+') &&
                              !RegExp(r'^\+[1-9]\d{0,3}$')
                                  .hasMatch(v?.trim() ?? '')
                          ? 'Enter a country code, such as +91.'
                          : null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: phone,
                    enabled: !busy && !loading,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Phone number (optional)',
                      helperText: 'You can enter a full international number.',
                    ),
                    validator: (_) {
                      final value = normalizedPhone;
                      return value != null &&
                              !RegExp(r'^\+[1-9]\d{1,14}$').hasMatch(value)
                          ? 'Enter a valid international number.'
                          : null;
                    },
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 16),
                    Semantics(liveRegion: true, child: Text(error!)),
                    if (loadFailed)
                      TextButton(
                        onPressed: loading ? null : load,
                        child: const Text('Retry'),
                      ),
                  ],
                  if (loading)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: busy || loading || loadFailed ? null : save,
                    child: Text(busy ? 'Saving…' : 'Save contact'),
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
