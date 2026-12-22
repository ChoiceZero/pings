import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';

import 'package:material_ui/material_ui.dart';

import 'background.dart';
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
        content: const Text(
          'Every saved notification will be deleted, except archived ones. Export first to keep a copy.',
        ),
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
            const PermissionsGroup(),
            const BackgroundGroup(),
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
            if (Platform.isAndroid)
              Group(
                title: 'Opening',
                children: [
                  SwitchListTile(
                    secondary: const Icon(Icons.open_in_new),
                    title: const Text('Open in the app'),
                    subtitle: const Text(
                      'Links open in their app, and "Open app" goes where the notification would',
                    ),
                    value: db.directOpen,
                    onChanged: (v) => setState(
                      () => db.set('direct_open', v ? '1' : '0'),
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
                  subtitle: const Text('Delete every saved notification, except archived ones'),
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

/// Android permission checks (re-read on resume), or the desktop capture status.
/// Shared by Settings and the first-run setup.
class PermissionsGroup extends StatefulWidget {
  const PermissionsGroup({super.key});

  @override
  State<PermissionsGroup> createState() => _PermissionsGroupState();
}

class _PermissionsGroupState extends State<PermissionsGroup> {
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

  @override
  Widget build(BuildContext context) => Platform.isAndroid
      ? Group(
        title: 'Permissions',
        children: [
          _Check(
            ok: status['listener'] == true,
            title: 'Notification access',
            subtitle: 'Required to save notifications',
            onTap: () => android.invokeMethod('openListener'),
          ),
          _Check(
            ok: status['running'] == true,
            title: 'Listener',
            subtitle: 'Stopped. Tap to restart',
            okText: 'Running. Tap to restart',
            onTap: () async {
              await restartListener();
              await refresh();
            },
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
    : Group(
        title: 'Capture',
        children: [
          ListTile(
            leading: const Icon(Icons.hearing),
            title: Text(captureStatus),
          ),
        ],
      );
}

/// Rebinds the Android listener and waits up to 5 s for it to come back.
Future<void> restartListener() async {
  await android.invokeMethod('restartListener');
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final s = await android.invokeMapMethod<Object?, Object?>('status');
    if (s?['running'] == true) return;
  }
}

/// Keep capturing when Pings is not on screen: Android's keep-alive notification,
/// or the desktop's hide-on-close, notice and login autostart.
class BackgroundGroup extends StatefulWidget {
  const BackgroundGroup({super.key});

  @override
  State<BackgroundGroup> createState() => _BackgroundGroupState();
}

class _BackgroundGroupState extends State<BackgroundGroup> {
  void toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  void setBackground(String key, bool v) {
    db.set(key, v ? '1' : '0');
    applyBackground();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => Group(
    title: 'Background',
    children: Platform.isAndroid
        ? [
            SwitchListTile(
              secondary: const Icon(Icons.push_pin_outlined),
              title: const Text('Persistent notification'),
              subtitle: const Text(
                'A silent notification so Android does not stop the listener',
              ),
              value: db.get('keepalive') == '1',
              onChanged: (v) async {
                db.set('keepalive', v ? '1' : '0');
                setState(() {});
                if (v) await android.invokeMethod('requestNotifications');
                await restartListener(); // the listener reads the setting when it connects
              },
            ),
          ]
        : [
            SwitchListTile(
              secondary: const Icon(Icons.layers_outlined),
              title: const Text('Keep running when closed'),
              subtitle: const Text(
                'Closing the window hides it and keeps saving. Open Pings again to show it',
              ),
              value: backgroundOn,
              onChanged: (v) => setBackground('background', v),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.notifications_paused_outlined),
              title: const Text('Notify when hidden'),
              subtitle: const Text('Say once that Pings is still running'),
              value: backgroundNotify,
              onChanged: backgroundOn ? (v) => setBackground('background_notify', v) : null,
            ),
            SwitchListTile(
              secondary: const Icon(Icons.login),
              title: const Text('Start at login'),
              subtitle: const Text('Start hidden and save from the moment you log in'),
              value: autostartOn,
              onChanged: (v) async {
                try {
                  await setAutostart(v);
                } on Exception catch (e) {
                  if (context.mounted) toast('Could not change autostart: $e');
                }
                if (mounted) setState(() {});
              },
            ),
            if (backgroundOn)
              const ListTile(
                leading: Icon(Icons.power_settings_new),
                title: Text('Quit Pings'),
                subtitle: Text('Stop saving until you open Pings again'),
                onTap: quitApp,
              ),
          ],
  );
}

class _Check extends StatelessWidget {
  const _Check({
    required this.ok,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.okText = 'Granted',
  });
  final bool ok;
  final String title, subtitle, okText;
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
    subtitle: Text(ok ? okText : subtitle),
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
          onTap: () => openLink(url),
        );
    final t = Theme.of(context).textTheme;
    final c = Theme.of(context).colorScheme;
    return ExpressivePage(
      title: 'About',
      slivers: [
        SliverList.list(
          children: [
            const SizedBox(height: 8),
            const Center(child: Logo()),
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
              children: [
                // Opens the browser: Pings itself stays offline (no INTERNET permission).
                link(
                  Icons.system_update_outlined,
                  'Check for updates',
                  'Open the latest release. You have $appVersion',
                  '$repo/releases/latest',
                ),
              ],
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
class Logo extends StatefulWidget {
  const Logo({super.key});

  @override
  State<Logo> createState() => _LogoState();
}

class _LogoState extends State<Logo> with SingleTickerProviderStateMixin {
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
