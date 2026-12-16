import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'history.dart';
import 'main.dart';
import 'ui.dart';

class StatsPage extends StatelessWidget {
  const StatsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final apps = db.apps().where((a) => a.$3 > 0).toList();
    final total = apps.fold(0, (s, a) => s + a.$3);
    final week = db.perDay(7);
    final hours = db.perHour();
    final c = Theme.of(context).colorScheme;
    final now = DateTime.now();
    const days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    return ExpressivePage(
      title: 'Statistics',
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _Hero(
                  'Total',
                  total,
                  MaterialShapes.cookie9Sided,
                  c.primaryContainer,
                  c.onPrimaryContainer,
                ),
                _Hero(
                  'Today',
                  week.last,
                  MaterialShapes.sunny,
                  c.tertiaryContainer,
                  c.onTertiaryContainer,
                ),
                _Hero(
                  'Apps',
                  apps.length,
                  MaterialShapes.clover4Leaf,
                  c.secondaryContainer,
                  c.onSecondaryContainer,
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Group(
            title: 'Last 7 days',
            children: [
              _Bars(week, [
                for (var i = 6; i >= 0; i--)
                  days[now.subtract(Duration(days: i)).weekday - 1],
              ], highlightLast: true),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Group(
            title: 'By hour of day',
            children: [
              _Bars(hours, [
                for (var h = 0; h < 24; h++) h % 6 == 0 ? two(h) : '',
              ]),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Group(
            title: 'Top apps',
            children: [
              for (final (app, name, n) in apps.take(10))
                ListTile(
                  leading: AppAvatar(name, id: app),
                  title: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: n / apps.first.$3),
                      duration: springTime,
                      curve: springCurve,
                      builder: (context, v, _) => LinearProgressIndicator(
                        value: v,
                        minHeight: 8,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  trailing: Text(
                    '$n',
                    style: Theme.of(context).textTheme.titleMediumEmphasized,
                  ),
                ),
              if (apps.isEmpty) const ListTile(title: Text('No data yet')),
            ],
          ),
        ),
      ],
    );
  }
}

/// A big number on an M3 Expressive shape.
class _Hero extends StatelessWidget {
  const _Hero(this.label, this.value, this.shape, this.bg, this.fg);
  final String label;
  final int value;
  final RoundedPolygon shape;
  final Color bg, fg;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Expanded(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.6, end: 1),
        duration: springTime,
        curve: springCurve,
        builder: (context, s, child) => Transform.scale(scale: s, child: child),
        child: AspectRatio(
          aspectRatio: 1,
          child: Container(
            margin: const EdgeInsets.all(6),
            decoration: ShapeDecoration(
              color: bg,
              shape: MaterialShapeBorder(shape: shape),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  child: Text(
                    '$value',
                    style: t.displaySmallEmphasized?.copyWith(color: fg),
                  ),
                ),
                Text(label, style: t.labelLargeEmphasized?.copyWith(color: fg)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Bars extends StatelessWidget {
  const _Bars(this.values, this.labels, {this.highlightLast = false});
  final List<int> values;
  final List<String> labels;
  final bool highlightLast;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final peak = max(1, values.reduce(max));
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 20, 12, 12),
      child: SizedBox(
        height: 160,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < values.length; i++)
              Expanded(
                child: Tooltip(
                  message: '${values[i]}',
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      // Flexible: the bar gives way to the label at large font scales.
                      Flexible(
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: values[i] / peak),
                          duration: springTime,
                          curve: springCurve,
                          builder: (context, v, _) => Container(
                            height: max(0, 124 * v) + 8,
                            margin: EdgeInsets.symmetric(
                              horizontal: values.length > 12 ? 1.5 : 6,
                            ),
                            decoration: BoxDecoration(
                              color: highlightLast && i == values.length - 1
                                  ? c.tertiary
                                  : values[i] == 0
                                  ? c.surfaceContainerHighest
                                  : c.primary,
                              borderRadius: BorderRadius.circular(
                                values.length > 12 ? 4 : 12,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        labels[i],
                        style: Theme.of(context).textTheme.labelSmallEmphasized,
                        softWrap: false,
                        overflow: TextOverflow.visible,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
