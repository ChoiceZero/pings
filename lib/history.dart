import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'capture.dart';

import 'db.dart';
import 'main.dart';
import 'ui.dart';

/// http(s) links in notification text, deduped, trailing punctuation trimmed.
List<String> findLinks(String text) => {
  for (final m in RegExp(r'https?://[^\s<>"]+').allMatches(text))
    m[0]!.replaceAll(RegExp(r'[.,;:!?)\]]+$'), ''),
}.where((u) => Uri.tryParse(u)?.host.isNotEmpty ?? false).toList();

String two(int n) => n.toString().padLeft(2, '0');

String formatTime(DateTime t) {
  final now = DateTime.now();
  final hm = '${two(t.hour)}:${two(t.minute)}';
  if (t.year == now.year && t.month == now.month && t.day == now.day) return hm;
  return '${two(t.day)}/${two(t.month)}/${t.year} $hm';
}

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String dayLabel(DateTime t) {
  final now = DateTime.now();
  final d = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(t.year, t.month, t.day)).inDays;
  if (d == 0) return 'Today';
  if (d == 1) return 'Yesterday';
  return '${t.day} ${_months[t.month - 1]}${t.year == now.year ? '' : ' ${t.year}'}';
}

/// A day header, or a ping with its position inside that day's group.
typedef DayRow = ({String? header, Ping? ping, int i, int n});

List<DayRow> groupByDay(List<Ping> pings) {
  final rows = <DayRow>[];
  for (var s = 0; s < pings.length;) {
    final label = dayLabel(pings[s].time);
    var e = s;
    while (e < pings.length && dayLabel(pings[e].time) == label) {
      e++;
    }
    rows.add((header: label, ping: null, i: 0, n: 0));
    for (var k = s; k < e; k++) {
      rows.add((header: null, ping: pings[k], i: k - s, n: e - s));
    }
    s = e;
  }
  return rows;
}

/// The history, or with [archive] the notifications kept for good.
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key, this.archive = false});
  final bool archive;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  String query = '';
  (String, String)? app; // (id, name)
  DateTimeRange? range;
  bool get filtered => query.isNotEmpty || app != null || range != null;
  late List<Ping> pings = db.list(archive: widget.archive);
  late List<DayRow> rows = groupByDay(pings);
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
    final r = range;
    pings = db.list(
      archive: widget.archive,
      query: query,
      app: app?.$1,
      from: r?.start,
      // The picker gives whole days; include all of the end day.
      to: r == null ? null : DateTime(r.end.year, r.end.month, r.end.day + 1),
    );
    rows = groupByDay(pings);
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 840;
    return ExpressivePage(
      title: widget.archive ? 'Archive' : 'Pings',
      actions: [
        if (!widget.archive)
          IconButton(
            tooltip: 'Clear history',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: pings.isEmpty ? null : confirmClear,
          ),
      ],
      bottom: PreferredSize(
        preferredSize: Size.fromHeight(wide ? 68 : 116),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Flex(
            direction: wide ? Axis.horizontal : Axis.vertical,
            children: [
              Expanded(
                flex: wide ? 1 : 0,
                child: SearchBar(
                  hintText: 'Search notifications',
                  leading: const Icon(Icons.search),
                  elevation: const WidgetStatePropertyAll(0),
                  backgroundColor: WidgetStatePropertyAll(
                    t.colorScheme.surfaceContainerHigh,
                  ),
                  onChanged: (q) {
                    query = q;
                    reload();
                  },
                ),
              ),
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  shrinkWrap: wide,
                  padding: wide
                      ? const EdgeInsets.only(left: 12)
                      : const EdgeInsets.only(top: 8),
                  children: [
                    InputChip(
                      avatar: const Icon(Icons.apps),
                      label: Text(app?.$2 ?? 'App'),
                      selected: app != null,
                      showCheckmark: false,
                      onPressed: pickApp,
                      onDeleted: app == null
                          ? null
                          : () {
                              app = null;
                              reload();
                            },
                    ),
                    const SizedBox(width: 8),
                    InputChip(
                      avatar: const Icon(Icons.date_range),
                      label: Text(range == null ? 'Date' : rangeLabel(range!)),
                      selected: range != null,
                      showCheckmark: false,
                      onPressed: pickRange,
                      onDeleted: range == null
                          ? null
                          : () {
                              range = null;
                              reload();
                            },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      slivers: [
        if (pings.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!filtered && !widget.archive)
                  LoadingIndicator.contained(
                    constraints: const BoxConstraints.tightFor(
                      width: 120,
                      height: 120,
                    ),
                    semanticsLabel: 'Waiting for notifications',
                  )
                else
                  Icon(
                    filtered ? Icons.search_off : Icons.archive_outlined,
                    size: 72,
                    color: t.colorScheme.primary,
                  ),
                const SizedBox(height: 24),
                Text(
                  filtered
                      ? 'No matches'
                      : widget.archive
                      ? 'Nothing archived'
                      : 'Listening…',
                  style: t.textTheme.headlineSmallEmphasized,
                ),
                const SizedBox(height: 8),
                Text(
                  filtered
                      ? 'Try other words or filters'
                      : widget.archive
                      ? 'Archive a notification to keep it for good'
                      : 'New notifications land here',
                  style: t.textTheme.bodyLarge?.copyWith(
                    color: t.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.builder(
              itemCount: rows.length,
              itemBuilder: (context, k) {
                final r = rows[k];
                if (r.header != null) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(8, 20, 8, 10),
                    child: Text(
                      r.header!,
                      style: t.textTheme.titleSmallEmphasized?.copyWith(
                        color: t.colorScheme.primary,
                      ),
                    ),
                  );
                }
                final p = r.ping!;
                final radius = Group.radius(r.i, r.n);
                return Padding(
                  padding: EdgeInsets.only(top: r.i == 0 ? 0 : 2),
                  child: Dismissible(
                    key: ValueKey(p.id),
                    // Archived ones leave only through Unarchive: no accidental swipes.
                    direction: widget.archive
                        ? DismissDirection.none
                        : DismissDirection.horizontal,
                    background: Container(
                      decoration: BoxDecoration(
                        color: t.colorScheme.errorContainer,
                        borderRadius: radius,
                      ),
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Icon(
                        Icons.delete_outline,
                        color: t.colorScheme.onErrorContainer,
                      ),
                    ),
                    onDismissed: (_) {
                      db.delete(p.id);
                      setState(() {
                        pings.remove(p);
                        rows = groupByDay(pings);
                      });
                    },
                    child: Material(
                      color: t.colorScheme.surfaceContainer,
                      borderRadius: radius,
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        leading: AppAvatar(p.appName, id: p.app),
                        title: Text(
                          p.title.isEmpty ? p.appName : p.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.titleMediumEmphasized,
                        ),
                        subtitle: Text(
                          p.body,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Text(
                          '${two(p.time.hour)}:${two(p.time.minute)}',
                          style: t.textTheme.labelMedium?.copyWith(
                            color: t.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        onTap: () => showDetail(p),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  void showDetail(Ping p) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) {
      final t = Theme.of(context);
      final saved = db.isArchived(p);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  AppAvatar(p.appName, id: p.app, size: 64),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.appName,
                          style: t.textTheme.titleLargeEmphasized,
                        ),
                        Text(
                          '${p.app} · ${formatTime(p.time)}',
                          style: t.textTheme.bodyMedium?.copyWith(
                            color: t.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              if (p.title.isNotEmpty)
                SelectableText(
                  p.title,
                  style: t.textTheme.headlineSmallEmphasized,
                ),
              const SizedBox(height: 8),
              SelectableText(p.body, style: t.textTheme.bodyLarge),
              const SizedBox(height: 24),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final url in findLinks('${p.title}\n${p.body}'))
                    ActionChip(
                      avatar: const Icon(Icons.link),
                      label: Text(
                        Uri.parse(url).host,
                        overflow: TextOverflow.ellipsis,
                      ),
                      tooltip: url,
                      onPressed: () => openPingLink(url),
                    ),
                  if (Platform.isAndroid)
                    FilledButton.icon(
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Open app'),
                      onPressed: () async {
                        final ok =
                            await android.invokeMethod<bool>('openApp', {
                              'app': p.app,
                              'time': p.time.millisecondsSinceEpoch,
                              'title': p.title,
                              'body': p.body,
                              'direct': db.directOpen,
                            }) ??
                            false;
                        if (!context.mounted) return;
                        if (ok) {
                          Navigator.pop(context);
                        } else {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('${p.appName} cannot be opened'),
                            ),
                          );
                        }
                      },
                    ),
                  FilledButton.tonalIcon(
                    icon: Icon(
                      saved ? Icons.unarchive_outlined : Icons.archive_outlined,
                    ),
                    label: Text(saved ? 'Unarchive' : 'Archive'),
                    onPressed: () {
                      Navigator.pop(context);
                      setArchived(p, !saved);
                    },
                  ),
                  FilledButton.tonalIcon(
                    icon: const Icon(Icons.copy),
                    label: const Text('Copy'),
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: '${p.title}\n${p.body}'.trim()),
                      );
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
                ],
              ),
            ],
          ),
        ),
      );
    },
  );

  void setArchived(Ping p, bool archived) {
    archived ? db.archive(p) : db.unarchive(p);
    reload();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(archived ? 'Archived' : 'Removed from archive'),
        persist: false,
        // The archive may hold the only copy left, so removal can be undone.
        action: archived
            ? null
            : SnackBarAction(
                label: 'Undo',
                onPressed: () {
                  db.archive(p);
                  if (mounted) reload();
                },
              ),
      ),
    );
  }

  Future<void> pickApp() async {
    final apps = db
        .apps(archive: widget.archive)
        .where((a) => a.$3 > 0)
        .toList();
    final picked = await showModalBottomSheet<(String, String)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final (id, name, n) in apps)
                ListTile(
                  leading: AppAvatar(name, id: id),
                  title: Text(name),
                  subtitle: Text('$n saved'),
                  selected: id == app?.$1,
                  onTap: () => Navigator.pop(context, (id, name)),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) {
      app = picked;
      reload();
    }
  }

  Future<void> pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      initialDateRange: range,
    );
    if (picked != null) {
      range = picked;
      reload();
    }
  }

  Future<void> confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.delete_sweep_outlined),
        title: const Text('Clear history?'),
        content: const Text(
          'Every saved notification will be deleted. Archived ones stay.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (ok == true) {
      db.clear();
      reload();
    }
  }
}

String rangeLabel(DateTimeRange r) {
  String d(DateTime t) => '${t.day} ${_months[t.month - 1].substring(0, 3)}';
  return DateUtils.isSameDay(r.start, r.end)
      ? d(r.start)
      : '${d(r.start)} – ${d(r.end)}';
}

/// A link from a notification. On Android: the app that claims it when direct open is
/// on, else a browser tab. [openLink] covers what neither can open.
Future<void> openPingLink(String url) async {
  if (Platform.isAndroid &&
      await android.invokeMethod<bool>('openLink', {
            'url': url,
            'direct': db.directOpen,
          }) ==
          true) {
    return;
  }
  await openLink(url);
}

/// Opens a link inside the app (Custom Tab on Android); desktop has no in-app browser.
Future<void> openLink(String url) => launchUrl(
  Uri.parse(url),
  mode: Platform.isAndroid
      ? LaunchMode.inAppBrowserView
      : LaunchMode.externalApplication,
);
