import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'main.dart';
import 'settings.dart';
import 'ui.dart';

/// First-run setup: a welcome page, then the permissions Pings needs.
class SetupPage extends StatefulWidget {
  const SetupPage({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  final pages = PageController();
  int page = 0;

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  void next() {
    if (page == 1) {
      db.set('setup_done', '1');
      widget.onDone();
      return;
    }
    pages.nextPage(duration: springTime, curve: springCurve);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    Widget text(String s, TextStyle? style) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Text(s, style: style, textAlign: TextAlign.center),
    );
    final muted = t.textTheme.bodyLarge?.copyWith(
      color: t.colorScheme.onSurfaceVariant,
    );
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: PageView(
                controller: pages,
                onPageChanged: (i) => setState(() => page = i),
                children: [
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Logo(),
                      const SizedBox(height: 32),
                      text(
                        'Welcome to Pings',
                        t.textTheme.displaySmallEmphasized,
                      ),
                      const SizedBox(height: 12),
                      text(
                        'Every notification, saved on this device. No account, no network.',
                        muted,
                      ),
                    ],
                  ),
                  ListView(
                    children: [
                      const SizedBox(height: 48),
                      text('Allow access', t.textTheme.displaySmallEmphasized),
                      const SizedBox(height: 12),
                      text(
                        Platform.isAndroid
                            ? 'Pings needs notification access to save what you receive. '
                                  'Tap each item to grant it; you can change them later in Settings.'
                            : 'Pings saves notifications while it runs. Nothing to grant here.',
                        muted,
                      ),
                      const SizedBox(height: 16),
                      const PermissionsGroup(),
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Row(
                children: [
                  for (var i = 0; i < 2; i++)
                    AnimatedContainer(
                      duration: springTime,
                      curve: springCurve,
                      margin: const EdgeInsets.only(right: 6),
                      width: i == page ? 24 : 8,
                      height: 8,
                      decoration: ShapeDecoration(
                        shape: const StadiumBorder(),
                        color: i == page
                            ? t.colorScheme.primary
                            : t.colorScheme.outlineVariant,
                      ),
                    ),
                  const Spacer(),
                  FilledButton(
                    onPressed: next,
                    child: Text(page == 0 ? 'Get started' : 'Done'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
