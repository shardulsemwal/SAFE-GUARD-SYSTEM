import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../auth/data/auth_repository.dart';
import '../../location/location_card.dart';
import '../../monitoring/monitoring_card.dart';
import '../../sos/synthetic_queue_widgets.dart';

const _paths = ['/welcome', '/contacts', '/alerts', '/profile'];
const _ink = Color(0xFF123B38);
const _muted = Color(0xFF526C69);
const _surface = Color(0xFFF3F8F7);

class DashboardShell extends StatelessWidget {
  const DashboardShell({super.key, required this.path, required this.child});
  final String path;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final selected = path.startsWith('/contacts/') ? 1 : _paths.indexOf(path);
    return Scaffold(
      body: child,
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected < 0 ? 0 : selected,
        onDestinationSelected: (index) => context.go(_paths[index]),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people),
            label: 'Contacts',
          ),
          NavigationDestination(
            icon: Icon(Icons.notifications_none),
            selectedIcon: Icon(Icons.notifications),
            label: 'Alerts',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

class DashboardHome extends ConsumerWidget {
  const DashboardHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rawName = ref.watch(authSessionProvider).value?.name?.trim();
    final name = rawName == null || rawName.isEmpty
        ? null
        : rawName.split(RegExp(r'\s+')).first;
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: _surface,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.shield_outlined,
                      color: Color(0xFF00695C),
                      size: 30,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'SAFEGUARD',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: _ink,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.3,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 30),
                Text(
                  name == null ? 'Welcome to SafeGuard' : 'Hello, $name',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: _ink,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Your safety dashboard',
                  style: theme.textTheme.bodyLarge?.copyWith(color: _muted),
                ),
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: const Color(0xFFDCEAE7)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.info_outline,
                            color: Color(0xFF00695C),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Safety features inactive',
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: _ink,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'SOS and emergency alerts are not available. Experimental monitoring cannot send alerts.',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: _muted,
                        ),
                      ),
                      const SizedBox(height: 24),
                      FilledButton.icon(
                        onPressed: null,
                        style: ButtonStyle(
                          minimumSize: const WidgetStatePropertyAll(
                            Size.fromHeight(64),
                          ),
                          backgroundColor: const WidgetStatePropertyAll(
                            Color(0xFFE0EAE8),
                          ),
                          foregroundColor: const WidgetStatePropertyAll(
                            Color(0xFF425D59),
                          ),
                          shape: WidgetStatePropertyAll(
                            RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.sos),
                        label: const Text('SOS · Not available yet'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                const LocationCard(),
                const SizedBox(height: 20),
                const MonitoringCard(),
                const SyntheticQueuePanel(),
                const SizedBox(height: 28),
                Text(
                  'Your safety network',
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: _ink,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                _FeatureTile(
                  icon: Icons.people_outline,
                  title: 'Emergency contacts',
                  subtitle: 'Manage saved contacts',
                  onTap: () => context.go('/contacts'),
                ),
                const SizedBox(height: 10),
                _FeatureTile(
                  icon: Icons.notifications_none,
                  title: 'Alerts',
                  subtitle: 'Not available yet',
                  onTap: () => context.go('/alerts'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FeatureTile extends StatelessWidget {
  const _FeatureTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(18),
    child: ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      leading: Icon(icon, color: const Color(0xFF00695C)),
      title: Text(
        title,
        style: const TextStyle(color: _ink, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(subtitle, style: const TextStyle(color: _muted)),
      trailing: const Icon(Icons.chevron_right, color: _muted),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
  );
}

class UnavailableSafetyPage extends StatelessWidget {
  const UnavailableSafetyPage.alerts({super.key})
    : title = 'Alerts',
      icon = Icons.notifications_none,
      description =
          'Alerts are not available yet. This screen does not show emergency activity.';
  final String title;
  final IconData icon;
  final String description;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _surface,
    appBar: AppBar(title: Text(title), backgroundColor: _surface),
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 56, color: const Color(0xFF00695C)),
                const SizedBox(height: 24),
                Text(
                  'Not available yet',
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(color: _ink, fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Text(
                  description,
                  style: Theme.of(context).textTheme.bodyLarge
                      ?.copyWith(color: _muted),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
