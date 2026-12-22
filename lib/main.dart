import 'dart:io';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'background.dart';
import 'capture.dart';
import 'db.dart';
import 'history.dart';
import 'settings.dart';
import 'setup.dart';
import 'stats.dart';
import 'ui.dart';

late final Db db;

/// App support dir; on Android NotifListener.kt also writes icons/ here.
late final String dataDir;

/// Cached icon for an app id. Unsafe chars become `_`, so ids (also imported ones)
/// can't leave icons/; Android package names map to the file NotifListener.kt writes.
File iconFile(String id) => File('$dataDir/icons/${id.replaceAllMapped(
      RegExp(r'[^\w.-]'),
      (m) => '_${m[0]!.codeUnitAt(0).toRadixString(16)}',
    )}.png');
String captureStatus = '';

/// Bumped when theme settings change so the app rebuilds.
final themeChanged = ValueNotifier(0);

const seeds = [
  Color(0xFF16A34A),
  Color(0xFF2563EB),
  Color(0xFF7C3AED),
  Color(0xFFDB2777),
  Color(0xFFDC2626),
  Color(0xFFEA580C),
  Color(0xFFCA8A04),
  Color(0xFF0D9488),
];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = await getApplicationSupportDirectory();
  await dir.create(recursive: true);
  // On Android this is filesDir, where NotifListener.kt writes the same file.
  dataDir = dir.path;
  db = Db('$dataDir${Platform.pathSeparator}pings.db');
  if (!Platform.isAndroid) {
    captureStatus = startDesktopCapture(db);
    applyBackground();
  }
  if (Platform.isLinux && kReleaseMode) installDesktopEntry();
  runApp(const PingsApp());
}

/// Wayland shells show the icon of the desktop entry whose name matches the app id,
/// so a portable bundle registers itself (rewritten only when it moved).
void installDesktopEntry() {
  final env = Platform.environment;
  final xdg = env['XDG_DATA_HOME'] ?? '';
  final home = env['HOME'];
  if (xdg.isEmpty && home == null) return;
  final share = xdg.isNotEmpty ? xdg : '$home/.local/share';
  final entry = desktopEntry(Platform.resolvedExecutable);
  final file = File('$share/applications/$appId.desktop');
  try {
    if (file.existsSync() && file.readAsStringSync() == entry) return;
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(entry);
  } on FileSystemException {
    // Read-only home: the X11 window icon still works.
  }
}

const appId = 'io.github.choicezero.pings';

/// A desktop entry that runs [exe] with [args] (app menu, or login autostart).
String desktopEntry(String exe, {String args = ''}) {
  // Desktop entry spec: inside quotes escape " ` $ \ with a backslash, and % as %%.
  final quoted = exe
      .replaceAllMapped(RegExp(r'["`$\\]'), (m) => '\\${m[0]}')
      .replaceAll('%', '%%');
  return '[Desktop Entry]\n'
      'Type=Application\n'
      'Name=Pings\n'
      'Comment=Notification history\n'
      'Exec="$quoted"$args\n'
      'Icon=${File(exe).parent.path}/data/icon.png\n'
      'Categories=Utility;\n'
      'StartupWMClass=$appId\n';
}

class PingsApp extends StatelessWidget {
  const PingsApp({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: themeChanged,
    builder: (context, _, _) => DynamicColorBuilder(
      builder: (light, dark) {
        final useDynamic = db.get('dynamic') != '0';
        final seed = Color(
          int.tryParse(db.get('seed') ?? '') ?? seeds.first.toARGB32(),
        );
        ThemeData theme(Brightness b, ColorScheme? dyn) {
          final scheme =
              (useDynamic ? dyn?.harmonized() : null) ??
              ColorScheme.fromSeed(
                seedColor: seed,
                brightness: b,
                dynamicSchemeVariant: DynamicSchemeVariant.vibrant,
              );
          const expressive = StyleVariant.material3Expressive;
          return ThemeData(
            colorScheme: scheme,
            typography: Typography.material2025(
              platform: defaultTargetPlatform,
              colorScheme: scheme,
            ),
            filledButtonTheme: const FilledButtonThemeData(variant: expressive),
            outlinedButtonTheme: const OutlinedButtonThemeData(
              variant: expressive,
            ),
            textButtonTheme: const TextButtonThemeData(variant: expressive),
            elevatedButtonTheme: const ElevatedButtonThemeData(
              variant: expressive,
            ),
            iconButtonTheme: const IconButtonThemeData(variant: expressive),
            floatingActionButtonTheme: const FloatingActionButtonThemeData(
              variant: expressive,
            ),
            listTileTheme: const ListTileThemeData(
              contentPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            ),
            navigationBarTheme: NavigationBarThemeData(
              height: 76,
              indicatorShape: const StadiumBorder(),
            ),
            bottomSheetTheme: const BottomSheetThemeData(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(36)),
              ),
            ),
            dialogTheme: const DialogThemeData(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(36)),
              ),
            ),
          );
        }

        return MaterialApp(
          title: 'Pings',
          debugShowCheckedModeBanner: false,
          theme: theme(Brightness.light, light),
          darkTheme: theme(Brightness.dark, dark),
          themeMode: ThemeMode.values.byName(db.get('theme_mode') ?? 'system'),
          home: db.get('setup_done') == null
              ? SetupPage(onDone: () => themeChanged.value++)
              : const Home(),
        );
      },
    ),
  );
}

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 0;

  static const _dests = [
    (Icons.notifications_outlined, Icons.notifications, 'History'),
    (Icons.archive_outlined, Icons.archive, 'Archive'),
    (Icons.insights_outlined, Icons.insights, 'Statistics'),
    (Icons.settings_outlined, Icons.settings, 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Scaffold(
      extendBody: true, // pages scroll under the floating pill
      // The key stops History and Archive from sharing one State.
      body: [
        const HistoryPage(),
        const HistoryPage(key: ValueKey('archive'), archive: true),
        const StatsPage(),
        const SettingsPage(),
      ][tab],
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            // scaleDown: four items can outgrow a narrow screen or large text.
            Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Material(
              color: c.surfaceContainerHighest,
              shape: const StadiumBorder(),
              elevation: 6,
              shadowColor: c.shadow.withValues(alpha: 0.4),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (var i = 0; i < _dests.length; i++)
                    _NavItem(
                      icon: _dests[i].$1,
                      selectedIcon: _dests[i].$2,
                      label: _dests[i].$3,
                      selected: tab == i,
                      onTap: () => setState(() => tab = i),
                    ),
                ]),
              ),
            ))),
          ]),
        ),
      ),
    );
  }
}

/// A pill-shaped M3 Expressive nav item: icon only, or icon and label when selected.
class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final IconData icon, selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final fg = selected ? t.colorScheme.onSecondaryContainer : t.colorScheme.onSurfaceVariant;
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      excludeSemantics: true,
      inMutuallyExclusiveGroup: true,
      onTap: onTap,
      child: Tooltip(
        message: selected ? '' : label,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: AnimatedContainer(
            duration: springTime,
            curve: springCurve,
            height: 52,
            padding: EdgeInsets.symmetric(horizontal: selected ? 20 : 18),
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: selected ? t.colorScheme.secondaryContainer : Colors.transparent,
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(selected ? selectedIcon : icon, color: fg),
              AnimatedSize(
                duration: springTime,
                curve: springCurve,
                child: selected
                    ? Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(label, style: t.textTheme.labelLargeEmphasized?.copyWith(color: fg)),
                      )
                    : const SizedBox.shrink(),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
