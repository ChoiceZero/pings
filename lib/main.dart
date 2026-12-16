import 'dart:io';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'capture.dart';
import 'db.dart';
import 'history.dart';
import 'settings.dart';
import 'stats.dart';

late final Db db;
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
  db = Db('${dir.path}${Platform.pathSeparator}pings.db');
  if (!Platform.isAndroid) captureStatus = startDesktopCapture(db);
  runApp(const PingsApp());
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
              labelTextStyle: WidgetStateProperty.resolveWith(
                (s) => s.contains(WidgetState.selected)
                    ? const TextStyle(fontWeight: FontWeight.w700)
                    : null,
              ),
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
          home: const Home(),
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

  @override
  Widget build(BuildContext context) => Scaffold(
    body: [const HistoryPage(), const StatsPage(), const SettingsPage()][tab],
    bottomNavigationBar: NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: (i) => setState(() => tab = i),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.notifications_outlined),
          selectedIcon: Icon(Icons.notifications),
          label: 'History',
        ),
        NavigationDestination(
          icon: Icon(Icons.insights_outlined),
          selectedIcon: Icon(Icons.insights),
          label: 'Statistics',
        ),
        NavigationDestination(
          icon: Icon(Icons.settings_outlined),
          selectedIcon: Icon(Icons.settings),
          label: 'Settings',
        ),
      ],
    ),
  );
}
