import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'history.dart';
import 'main.dart';

class StatsPage extends StatelessWidget {
  const StatsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final apps = db.apps().where((a) => a.$3 > 0).toList();
    final total = apps.fold(0, (s, a) => s + a.$3);
    final week = db.perDay(7);
    final hours = db.perHour();
    final t = Theme.of(context).textTheme;
    final now = DateTime.now();
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

    return Scaffold(
      appBar: AppBar(title: const Text('Statistics')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(children: [
            _Tile('Total', '$total'),
            _Tile('Today', '${week.last}'),
            _Tile('Apps', '${apps.length}'),
          ]),
          const SizedBox(height: 24),
          Text('Last 7 days', style: t.titleMedium),
          const SizedBox(height: 8),
          _Bars(week,
              [for (var i = 6; i >= 0; i--) days[now.subtract(Duration(days: i)).weekday - 1]]),
          const SizedBox(height: 24),
          Text('By hour of day', style: t.titleMedium),
          const SizedBox(height: 8),
          _Bars(hours, [for (var h = 0; h < 24; h++) h % 6 == 0 ? two(h) : '']),
          const SizedBox(height: 24),
          Text('Top apps', style: t.titleMedium),
          for (final (_, name, n) in apps.take(10))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: AppAvatar(name),
              title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: LinearProgressIndicator(value: n / apps.first.$3),
              trailing: Text('$n'),
            ),
          if (apps.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No data yet')),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Card.filled(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              Text(value, style: Theme.of(context).textTheme.headlineMedium),
              Text(label, style: Theme.of(context).textTheme.labelMedium),
            ]),
          ),
        ),
      );
}

class _Bars extends StatelessWidget {
  const _Bars(this.values, this.labels);
  final List<int> values;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final peak = max(1, values.reduce(max));
    return SizedBox(
      height: 140,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < values.length; i++)
            Expanded(
              child: Tooltip(
                message: '${values[i]}',
                child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Container(
                    height: 110 * values[i] / peak + 2,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: c.primary,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(labels[i], style: Theme.of(context).textTheme.labelSmall, maxLines: 1),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}
