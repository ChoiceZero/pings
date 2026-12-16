import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'capture.dart';
import 'history.dart';
import 'main.dart';
import 'ui.dart';

const repo = 'https://github.com/ChoiceZero/pings';
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: 'dev');
const retentions = {
  1: '1 day',
  7: '1 week',
  30: '30 days',
  90: '90 days',
  365: '1 year',
  0: 'Forever',
};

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

  void toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> exportData() async {
    final now = DateTime.now();
    try {
      final saved = await FilePicker.saveFile(
        fileName: 'pings-${now.year}-${two(now.month)}-${two(now.day)}.json',
        bytes: utf8.encode(db.exportJson()),
        mimeType: 'application/json',
      );
      if (saved != null && mounted) toast('Exported');
    } on Exception catch (e) {
      if (mounted) toast('Export failed: $e');
    }
  }

  Future<void> importData() async {
    try {
      final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['json']);
      if (file == null) return;
      final added = db.importJson(utf8.decode(await file.readAsBytes()));
      if (mounted) {
        setState(() {});
        toast('Imported $added notifications');
      }
    } on FormatException {
      if (mounted) toast('That file is not a Pings export');
    } on Exception catch (e) {
      if (mounted) toast('Import failed: $e');
    }
  }

  Future<void> clearData() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.delete_forever_outlined),
        title: const Text('Clear history?'),
        content: const Text('Every saved notification will be deleted. Export first to keep a copy.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Clear')),
        ],
      ),
    );
    if (ok == true) {
      db.clear();
      if (mounted) {
        setState(() {});
        toast('History cleared');
      }
    }
  }

  void setTheme(String key, String value) {
    db.set(key, value);
    themeChanged.value++;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final seed = int.tryParse(db.get('seed') ?? '') ?? seeds.first.toARGB32();
    final dynamicOn = db.get('dynamic') != '0';
    return ExpressivePage(
      title: 'Settings',
      slivers: [
        SliverList.list(
          children: [
            if (Platform.isAndroid)
              Group(
                title: 'Permissions',
                children: [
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
                      final r = await android.invokeMethod<String>(
                        'shizukuGrant',
                      );
                      await refresh();
                      if (context.mounted && r != 'granted') {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              r == 'requested'
                                  ? 'Allow Pings in Shizuku, then tap again'
                                  : '$r',
                            ),
                          ),
                        );
                      }
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.app_settings_alt_outlined),
                    title: const Text('App info'),
                    subtitle: const Text(
                      'Allow background usage and restricted settings',
                    ),
                    onTap: () => android.invokeMethod('openAppInfo'),
                  ),
                ],
              )
            else
              Group(
                title: 'Capture',
                children: [
                  ListTile(
                    leading: const Icon(Icons.hearing),
                    title: Text(captureStatus),
                  ),
                ],
              ),
            Group(
              title: 'History',
              children: [
                ListTile(
                  leading: const Icon(Icons.history),
                  title: const Text('Keep notifications for'),
                  trailing: DropdownButton<int>(
                    value: retentions.containsKey(db.retentionDays)
                        ? db.retentionDays
                        : 30,
                    underline: const SizedBox(),
                    borderRadius: BorderRadius.circular(20),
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
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const ExclusionsPage(),
                    ),
                  ),
                ),
              ],
            ),
            Group(
              title: 'Appearance',
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'system',
                        icon: Icon(Icons.brightness_auto),
                        label: Text('System'),
                      ),
                      ButtonSegment(
                        value: 'light',
                        icon: Icon(Icons.light_mode),
                        label: Text('Light'),
                      ),
                      ButtonSegment(
                        value: 'dark',
                        icon: Icon(Icons.dark_mode),
                        label: Text('Dark'),
                      ),
                    ],
                    selected: {db.get('theme_mode') ?? 'system'},
                    onSelectionChanged: (s) => setTheme('theme_mode', s.first),
                  ),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.wallpaper),
                  title: const Text('System colors'),
                  subtitle: const Text(
                    'Use wallpaper or accent colors when available',
                  ),
                  value: dynamicOn,
                  onChanged: (v) => setTheme('dynamic', v ? '1' : '0'),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s in seeds)
                        _Swatch(
                          color: s,
                          selected: !dynamicOn && s.toARGB32() == seed,
                          onTap: () {
                            db.set('dynamic', '0');
                            setTheme('seed', '${s.toARGB32()}');
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
            Group(
              title: 'Data',
              children: [
                ListTile(
                  leading: const Icon(Icons.upload_file),
                  title: const Text('Export'),
                  subtitle: const Text('Save every notification to a JSON file'),
                  onTap: exportData,
                ),
                ListTile(
                  leading: const Icon(Icons.download),
                  title: const Text('Import'),
                  subtitle: const Text('Merge a Pings export into this history'),
                  onTap: importData,
                ),
                ListTile(
                  leading: Icon(Icons.delete_forever_outlined, color: Theme.of(context).colorScheme.error),
                  title: const Text('Clear history'),
                  subtitle: const Text('Delete every saved notification'),
                  onTap: clearData,
                ),
              ],
            ),
            Group(
              children: [
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('About'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => const AboutPage()),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

/// A theme color that morphs from a circle into a cookie when picked.
class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.selected,
    required this.onTap,
  });
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Theme color',
    selected: selected,
    button: true,
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: SizedBox.square(
        dimension: 56,
        child: Center(
          child: AnimatedContainer(
            duration: springTime,
            curve: springCurve,
            width: selected ? 56 : 44,
            height: selected ? 56 : 44,
            decoration: ShapeDecoration(
              color: color,
              shape: MaterialShapeBorder(
                shape: selected
                    ? MaterialShapes.cookie9Sided
                    : MaterialShapes.circle,
              ),
            ),
            child: selected
                ? const Icon(Icons.check, color: Colors.white)
                : null,
          ),
        ),
      ),
    ),
  );
}

class _Check extends StatelessWidget {
  const _Check({
    required this.ok,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final bool ok;
  final String title, subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(
      ok ? Icons.check_circle : Icons.error_outline,
      color: ok
          ? Theme.of(context).colorScheme.primary
          : Theme.of(context).colorScheme.error,
    ),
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
    return ExpressivePage(
      title: 'Excluded apps',
      slivers: [
        if (apps.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Text('Apps appear here after their first notification'),
            ),
          )
        else
          SliverToBoxAdapter(
            child: Group(
              children: [
                for (final (app, name, n) in apps)
                  SwitchListTile(
                    secondary: AppAvatar(name, id: app),
                    title: Text(name),
                    subtitle: Text('$app · $n saved'),
                    value: db.isExcluded(app),
                    onChanged: (v) => setState(() => db.setExcluded(app, v)),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    Widget link(IconData icon, String title, String subtitle, String url) =>
        ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: const Icon(Icons.open_in_new),
          onTap: () =>
              launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
        );
    final t = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    return ExpressivePage(
      title: 'About',
      slivers: [
        SliverList.list(
          children: [
            const SizedBox(height: 8),
            const Center(child: _Logo()),
            const SizedBox(height: 20),
            Center(child: Text('Pings', style: t.displaySmallEmphasized)),
            const SizedBox(height: 8),
            Center(
              child: Chip(
                avatar: const Icon(Icons.verified_outlined, size: 18),
                label: Text('Version $appVersion'),
                shape: const StadiumBorder(),
                side: BorderSide.none,
                backgroundColor: c.secondaryContainer,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 16, 32, 8),
              child: Text(
                'A light notification history. Everything stays on this device: '
                'Pings never sends your notifications anywhere.',
                textAlign: TextAlign.center,
                style: t.bodyLarge?.copyWith(color: c.onSurfaceVariant),
              ),
            ),
            Group(
              title: 'Project',
              children: [
                link(
                  Icons.code,
                  'Source code',
                  'github.com/ChoiceZero/pings',
                  repo,
                ),
                link(
                  Icons.bug_report_outlined,
                  'Report an issue',
                  'Bugs and feature requests',
                  '$repo/issues',
                ),
                link(
                  Icons.new_releases_outlined,
                  'Releases',
                  'Changelog and downloads',
                  '$repo/releases',
                ),
              ],
            ),
            Group(
              title: 'Developer',
              children: [
                link(
                  Icons.person_outline,
                  'ChoiceZero',
                  'github.com/ChoiceZero',
                  'https://github.com/ChoiceZero',
                ),
                link(
                  Icons.favorite_outline,
                  'Support me',
                  'Sponsor on GitHub',
                  'https://github.com/sponsors/ChoiceZero',
                ),
              ],
            ),
            Group(
              title: 'Legal',
              children: [
                link(
                  Icons.gavel,
                  'License',
                  'MIT License',
                  '$repo/blob/main/LICENSE',
                ),
                link(
                  Icons.privacy_tip_outlined,
                  'Privacy',
                  'No data collection',
                  '$repo/blob/main/PRIVACY.md',
                ),
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('Open source licenses'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: 'Pings',
                    applicationVersion: appVersion,
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

/// The app mark (assets/icon.svg): a bell on a slowly turning cookie that morphs on tap.
class _Logo extends StatefulWidget {
  const _Logo();

  @override
  State<_Logo> createState() => _LogoState();
}

class _LogoState extends State<_Logo> with SingleTickerProviderStateMixin {
  late final spin = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 20),
  )..repeat();
  bool alt = false;

  @override
  void dispose() {
    spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: () => setState(() => alt = !alt),
      child: SizedBox.square(
        dimension: 132,
        child: Stack(
          alignment: Alignment.center,
          children: [
            RotationTransition(
              turns: spin,
              child: AnimatedContainer(
                duration: springTime,
                curve: springCurve,
                width: 132,
                height: 132,
                decoration: ShapeDecoration(
                  color: c.primary,
                  shape: MaterialShapeBorder(
                    shape: alt
                        ? MaterialShapes.softBurst
                        : MaterialShapes.cookie9Sided,
                  ),
                ),
              ),
            ),
            Icon(Icons.notifications_active, size: 64, color: c.onPrimary),
          ],
        ),
      ),
    );
  }
}
