import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'capture.dart';
import 'history.dart';
import 'main.dart';

const repo = 'https://github.com/ChoiceZero/pings';
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');
const retentions = {1: '1 day', 7: '1 week', 30: '30 days', 90: '90 days', 365: '1 year', 0: 'Forever'};

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  Map<Object?, Object?> status = {};
  late final AppLifecycleListener lifecycle;

  @override
  void initState() {
    super.initState();
    // Permissions are granted in system screens; re-check when the user comes back.
    lifecycle = AppLifecycleListener(onResume: refresh);
    refresh();
  }

  @override
  void dispose() {
    lifecycle.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    if (!Platform.isAndroid) return;
    final s = await android.invokeMapMethod<Object?, Object?>('status');
    if (mounted) setState(() => status = s ?? {});
  }

  void setTheme(String key, String value) {
    db.set(key, value);
    themeChanged.value++;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final seed = int.tryParse(db.get('seed') ?? '') ?? seeds.first.toARGB32();
    final dynamicOn = db.get('dynamic') != '0';
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(children: [
        if (Platform.isAndroid) ...[
          const _Header('Permissions'),
          _Check(
            ok: status['listener'] == true,
            title: 'Notification access',
            subtitle: 'Required to save notifications',
            onTap: () => android.invokeMethod('openListener'),
          ),
          _Check(
            ok: status['battery'] == true,
            title: 'No battery optimization',
            subtitle: 'Keeps Pings running in the background',
            onTap: () => android.invokeMethod('openBattery'),
          ),
          ListTile(
            leading: const Icon(Icons.terminal),
            title: const Text('Grant everything with Shizuku'),
            subtitle: Text(switch (status['shizuku']) {
              'granted' => 'Shizuku ready',
              'denied' => 'Tap to allow Pings in Shizuku',
              _ => 'Shizuku is not running',
            }),
            enabled: status['shizuku'] != 'missing',
            onTap: () async {
              final r = await android.invokeMethod<String>('shizukuGrant');
              await refresh();
              if (context.mounted && r != 'granted') {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(r == 'requested' ? 'Allow Pings in Shizuku, then tap again' : '$r')));
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.app_settings_alt_outlined),
            title: const Text('App info'),
            subtitle: const Text('Allow background usage and restricted settings'),
            onTap: () => android.invokeMethod('openAppInfo'),
          ),
        ] else ...[
          const _Header('Capture'),
          ListTile(leading: const Icon(Icons.hearing), title: Text(captureStatus)),
        ],
        const _Header('History'),
        ListTile(
          leading: const Icon(Icons.history),
          title: const Text('Keep notifications for'),
          trailing: DropdownButton<int>(
            value: retentions.containsKey(db.retentionDays) ? db.retentionDays : 30,
            underline: const SizedBox(),
            items: [
              for (final e in retentions.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => setState(() {
              db.set('retention_days', '$v');
              db.prune();
            }),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.block),
          title: const Text('Excluded apps'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(
              context, MaterialPageRoute<void>(builder: (_) => const ExclusionsPage())),
        ),
        const _Header('Appearance'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'system', icon: Icon(Icons.brightness_auto), label: Text('System')),
              ButtonSegment(value: 'light', icon: Icon(Icons.light_mode), label: Text('Light')),
              ButtonSegment(value: 'dark', icon: Icon(Icons.dark_mode), label: Text('Dark')),
            ],
            selected: {db.get('theme_mode') ?? 'system'},
            onSelectionChanged: (s) => setTheme('theme_mode', s.first),
          ),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.wallpaper),
          title: const Text('System colors'),
          subtitle: const Text('Use wallpaper or accent colors when available'),
          value: dynamicOn,
          onChanged: (v) => setTheme('dynamic', v ? '1' : '0'),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(spacing: 12, runSpacing: 12, children: [
            for (final s in seeds)
              Semantics(
                label: 'Theme color',
                selected: s.toARGB32() == seed,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () {
                    db.set('dynamic', '0');
                    setTheme('seed', '${s.toARGB32()}');
                  },
                  child: CircleAvatar(
                    radius: 22,
                    backgroundColor: s,
                    child: !dynamicOn && s.toARGB32() == seed
                        ? Icon(Icons.check, color: c.surface)
                        : null,
                  ),
                ),
              ),
          ]),
        ),
        const _Header('More'),
        ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('About'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(
              context, MaterialPageRoute<void>(builder: (_) => const AboutPage())),
        ),
      ]),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
        child: Text(text,
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(color: Theme.of(context).colorScheme.primary)),
      );
}

class _Check extends StatelessWidget {
  const _Check({required this.ok, required this.title, required this.subtitle, required this.onTap});
  final bool ok;
  final String title, subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(ok ? Icons.check_circle : Icons.error_outline,
            color: ok ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.error),
        title: Text(title),
        subtitle: Text(ok ? 'Granted' : subtitle),
        onTap: onTap,
      );
}

class ExclusionsPage extends StatefulWidget {
  const ExclusionsPage({super.key});

  @override
  State<ExclusionsPage> createState() => _ExclusionsPageState();
}

class _ExclusionsPageState extends State<ExclusionsPage> {
  @override
  Widget build(BuildContext context) {
    final apps = db.apps();
    return Scaffold(
      appBar: AppBar(title: const Text('Excluded apps')),
      body: apps.isEmpty
          ? const Center(child: Text('Apps appear here after their first notification'))
          : ListView(children: [
              for (final (app, name, n) in apps)
                SwitchListTile(
                  secondary: AppAvatar(name),
                  title: Text(name),
                  subtitle: Text('$app · $n saved'),
                  value: db.isExcluded(app),
                  onChanged: (v) => setState(() => db.setExcluded(app, v)),
                ),
            ]),
    );
  }
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    Widget link(IconData icon, String title, String subtitle, String url) => ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.open_in_new),
          onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
        );
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(children: [
        const SizedBox(height: 24),
        Center(
          child: CircleAvatar(
            radius: 40,
            backgroundColor: Theme.of(context).colorScheme.primary,
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
            child: Text('P', style: t.displaySmall?.copyWith(color: Theme.of(context).colorScheme.onPrimary)),
          ),
        ),
        const SizedBox(height: 12),
        Center(child: Text('Pings', style: t.headlineSmall)),
        Center(child: Text('Version $appVersion', style: t.bodyMedium)),
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text('A light notification history. Everything stays on this device: '
              'Pings never sends your notifications anywhere.'),
        ),
        const _Header('Project'),
        link(Icons.code, 'Source code', 'github.com/ChoiceZero/pings', repo),
        link(Icons.bug_report_outlined, 'Report an issue', 'Bugs and feature requests', '$repo/issues'),
        link(Icons.new_releases_outlined, 'Releases', 'Changelog and downloads', '$repo/releases'),
        const _Header('Developer'),
        link(Icons.person_outline, 'ChoiceZero', 'github.com/ChoiceZero', 'https://github.com/ChoiceZero'),
        link(Icons.favorite_outline, 'Support me', 'Sponsor on GitHub', 'https://github.com/sponsors/ChoiceZero'),
        const _Header('Legal'),
        link(Icons.gavel, 'License', 'MIT License', '$repo/blob/main/LICENSE'),
        link(Icons.privacy_tip_outlined, 'Privacy', 'No data collection', '$repo/blob/main/PRIVACY.md'),
        ListTile(
          leading: const Icon(Icons.description_outlined),
          title: const Text('Open source licenses'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showLicensePage(
              context: context, applicationName: 'Pings', applicationVersion: appVersion),
        ),
      ]),
    );
  }
}
