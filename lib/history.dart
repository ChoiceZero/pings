import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'db.dart';
import 'main.dart';

String two(int n) => n.toString().padLeft(2, '0');

String formatTime(DateTime t) {
  final now = DateTime.now();
  final hm = '${two(t.hour)}:${two(t.minute)}';
  if (t.year == now.year && t.month == now.month && t.day == now.day) return hm;
  return '${two(t.day)}/${two(t.month)}/${t.year} $hm';
}

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  String query = '';
  late List<Ping> pings = db.list();
  late int lastId = db.lastId;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    // The Android listener writes from another process, so poll the cheap MAX(id).
    timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (db.lastId != lastId) reload();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  void reload() => setState(() {
        lastId = db.lastId;
        pings = db.list(query: query);
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pings'),
        actions: [
          IconButton(
            tooltip: 'Clear history',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: pings.isEmpty ? null : confirmClear,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(72),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: SearchBar(
              hintText: 'Search notifications',
              leading: const Icon(Icons.search),
              elevation: const WidgetStatePropertyAll(0),
              onChanged: (q) {
                query = q;
                reload();
              },
            ),
          ),
        ),
      ),
      body: pings.isEmpty
          ? Center(
              child: Text(query.isEmpty ? 'No notifications saved yet' : 'No matches',
                  style: Theme.of(context).textTheme.bodyLarge))
          : ListView.builder(
              itemCount: pings.length,
              itemBuilder: (context, i) {
                final p = pings[i];
                return Dismissible(
                  key: ValueKey(p.id),
                  background: Container(color: Theme.of(context).colorScheme.errorContainer),
                  onDismissed: (_) {
                    db.delete(p.id);
                    pings.removeAt(i);
                  },
                  child: ListTile(
                    leading: AppAvatar(p.appName),
                    title: Text(p.title.isEmpty ? p.appName : p.title,
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(p.body, maxLines: 2, overflow: TextOverflow.ellipsis),
                    trailing: Text(formatTime(p.time),
                        style: Theme.of(context).textTheme.labelSmall),
                    onTap: () => showDetail(p),
                  ),
                );
              },
            ),
    );
  }

  void showDetail(Ping p) => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (context) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: AppAvatar(p.appName),
                  title: Text(p.appName),
                  subtitle: Text('${p.app}\n${formatTime(p.time)}'),
                ),
                if (p.title.isNotEmpty)
                  SelectableText(p.title, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                SelectableText(p.body),
                const SizedBox(height: 16),
                Wrap(spacing: 8, children: [
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.copy),
                    label: const Text('Copy'),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: '${p.title}\n${p.body}'.trim()));
                      Navigator.pop(context);
                    },
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.block),
                    label: Text('Exclude ${p.appName}'),
                    onPressed: () {
                      db.setExcluded(p.app, true);
                      Navigator.pop(context);
                    },
                  ),
                ]),
              ],
            ),
          ),
        ),
      );

  Future<void> confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear history?'),
        content: const Text('Every saved notification will be deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Clear')),
        ],
      ),
    );
    if (ok == true) {
      db.clear();
      reload();
    }
  }
}

class AppAvatar extends StatelessWidget {
  const AppAvatar(this.name, {super.key});
  final String name;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return CircleAvatar(
      backgroundColor: c.primaryContainer,
      foregroundColor: c.onPrimaryContainer,
      child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase()),
    );
  }
}
