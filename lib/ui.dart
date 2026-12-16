import 'dart:io';

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import 'main.dart';

/// Material 3 Expressive building blocks shared by every page.

/// The M3 Expressive default spatial spring (stiffness 380, damping 0.8) as a
/// curve, so implicit animations get its overshoot. Pair it with [springTime].
class SpringCurve extends Curve {
  SpringCurve(SpringDescription spring, this.seconds)
    : _sim = SpringSimulation(spring, 0, 1, 0);
  final SpringSimulation _sim;
  final double seconds;

  @override
  double transformInternal(double t) => _sim.x(t * seconds);
}

const springTime = Duration(milliseconds: 600);
final springCurve = SpringCurve(Springs.expressiveDefaultSpatial, 0.6);

/// Each app gets a stable shape and tonal color from its id.
final _shapes = [
  MaterialShapes.cookie9Sided,
  MaterialShapes.sunny,
  MaterialShapes.clover4Leaf,
  MaterialShapes.softBurst,
  MaterialShapes.pentagon,
  MaterialShapes.cookie6Sided,
  MaterialShapes.puffy,
  MaterialShapes.gem,
  MaterialShapes.flower,
  MaterialShapes.arch,
  MaterialShapes.ghostish,
  MaterialShapes.bun,
];

class AppAvatar extends StatelessWidget {
  const AppAvatar(this.name, {super.key, this.id, this.size = 44});
  final String name;
  final String? id;
  final double size;

  @override
  Widget build(BuildContext context) {
    // Real app icon when the Android listener cached one; otherwise a shaped initial.
    // Package names only: imported ids could otherwise point outside icons/.
    final icon = Platform.isAndroid && id != null && RegExp(r'^[\w.]+$').hasMatch(id!)
        ? File('$dataDir/icons/$id.png')
        : null;
    if (icon != null && icon.existsSync()) {
      return Image.file(
        icon,
        width: size,
        height: size,
        cacheWidth: 96,
        semanticLabel: name,
        errorBuilder: (context, _, _) => _initial(context),
      );
    }
    return _initial(context);
  }

  Widget _initial(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final h = (id ?? name).codeUnits.fold(
      7,
      (a, b) => (a * 31 + b) & 0x7fffffff,
    );
    final (bg, fg) = [
      (c.primaryFixedDim, c.onPrimaryFixed),
      (c.secondaryFixedDim, c.onSecondaryFixed),
      (c.tertiaryFixedDim, c.onTertiaryFixed),
    ][h % 3];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: bg,
        shape: MaterialShapeBorder(shape: _shapes[h % _shapes.length]),
      ),
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        style: Theme.of(context).textTheme.titleMediumEmphasized
            ?.copyWith(color: fg, fontSize: size * 0.42),
      ),
    );
  }
}

/// A page with a large collapsing header in the emphasized display style.
class ExpressivePage extends StatelessWidget {
  const ExpressivePage({
    super.key,
    required this.title,
    required this.slivers,
    this.actions,
    this.bottom,
  });
  final String title;
  final List<Widget> slivers;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          // The large app bar reads headlineMedium/titleLarge; swap in the emphasized styles.
          Theme(
            data: t.copyWith(
              textTheme: t.textTheme.copyWith(
                headlineMedium: t.textTheme.displaySmallEmphasized,
                titleLarge: t.textTheme.titleLargeEmphasized,
              ),
            ),
            child: SliverAppBar.large(
              title: Text(title),
              actions: actions,
              bottom: bottom,
            ),
          ),
          ...slivers,
          // Room for the floating nav pill.
          SliverPadding(
            padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 12),
          ),
        ],
      ),
    );
  }
}

/// M3 Expressive segmented list: one rounded container per item, tight gaps,
/// large outer corners and small inner ones.
class Group extends StatelessWidget {
  const Group({super.key, this.title, required this.children});
  final String? title;
  final List<Widget> children;

  static BorderRadius radius(int i, int n) {
    const big = Radius.circular(24), small = Radius.circular(6);
    return BorderRadius.vertical(
      top: i == 0 ? big : small,
      bottom: i == n - 1 ? big : small,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
              child: Text(
                title!,
                style: t.textTheme.titleSmallEmphasized?.copyWith(
                  color: t.colorScheme.primary,
                ),
              ),
            ),
          for (var i = 0; i < children.length; i++)
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 2),
              child: Material(
                color: t.colorScheme.surfaceContainer,
                borderRadius: radius(i, children.length),
                clipBehavior: Clip.antiAlias,
                child: children[i],
              ),
            ),
        ],
      ),
    );
  }
}
