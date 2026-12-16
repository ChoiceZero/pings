import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:sqlite3/sqlite3.dart';

import 'db.dart';

/// Android: the native NotificationListenerService writes to the DB itself;
/// this channel only reports and requests permissions.
const android = MethodChannel('pings');

/// Starts in-process capture on desktop. Returns a status line for Settings.
String startDesktopCapture(Db db) {
  if (Platform.isLinux) {
    _linux(db);
    return 'Listening on D-Bus (org.freedesktop.Notifications) while Pings runs.';
  }
  if (Platform.isWindows) {
    _windows(db);
    return 'Reading the Windows notification database while Pings runs.';
  }
  return 'Capture is not supported on this platform.';
}

Future<void> _linux(Db db) async {
  try {
    // shortcut: if Pings is killed, dbus-monitor lingers until the next Notify hits
    // its closed stdout (SIGPIPE). Use a D-Bus client library if that ever matters.
    final p = await Process.start('dbus-monitor', [
      '--session',
      "type='method_call',interface='org.freedesktop.Notifications',member='Notify'"
    ]);
    final parser = DbusNotifyParser((app, title, body) => db.insert(app, app, title, body));
    p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(parser.add);
  } on ProcessException {
    // dbus-monitor missing: nothing to capture, history still works.
  }
}

// shortcut: dbus-monitor does not escape quotes, so a multi-line string whose inner line
// ends with `"` is cut short. Switch to a D-Bus client library if users hit it.
/// Parses `dbus-monitor` output for Notify(app_name, replaces_id, icon, summary, body, ...).
class DbusNotifyParser {
  DbusNotifyParser(this.onNotify);
  final void Function(String app, String title, String body) onNotify;
  List<String>? _args;
  StringBuffer? _str;

  void add(String line) {
    if (line.startsWith('method call') && line.contains('member=Notify')) {
      _args = [];
      return;
    }
    final args = _args;
    if (args == null) return;
    if (_str != null) {
      _continueString(line);
      return;
    }
    final t = line.trimLeft();
    if (t.startsWith('string "')) {
      _str = StringBuffer();
      _continueString(t.substring(8), first: true);
    } else if (t.startsWith('uint32 ')) {
      args.add(t.substring(7));
    } else {
      _args = null; // reached the actions array: summary/body already read
    }
    _emitIfReady();
  }

  void _continueString(String part, {bool first = false}) {
    final s = _str!;
    if (!first) s.write('\n');
    if (part.endsWith('"') && !part.endsWith(r'\"')) {
      s.write(part.substring(0, part.length - 1));
      _args?.add(s.toString());
      _str = null;
      _emitIfReady();
    } else {
      s.write(part);
    }
  }

  void _emitIfReady() {
    final a = _args;
    if (a != null && a.length == 5) {
      _args = null;
      onNotify(a[0].isEmpty ? 'unknown' : a[0], a[3], a[4]);
    }
  }
}

// shortcut: untested on real Windows hardware; reads the private WPN database
// read-only and polls every 5 s. Swap for UserNotificationListener once packaged (MSIX).
void _windows(Db db) {
  final path =
      '${Platform.environment['LOCALAPPDATA']}\\Microsoft\\Windows\\Notifications\\wpndatabase.db';
  if (!File(path).existsSync()) return;
  var lastId = int.tryParse(db.get('wpn_last_id') ?? '') ?? -1;
  Timer.periodic(const Duration(seconds: 5), (_) {
    try {
      final wpn = sqlite3.open('file:${Uri.file(path).path}?mode=ro', uri: true);
      try {
        if (lastId < 0) {
          // First run: skip the backlog, start from now.
          lastId = wpn.select('SELECT COALESCE(MAX(Id),0) AS m FROM Notification').first['m'] as int;
        }
        for (final r in wpn.select(
            "SELECT n.Id, n.Payload, n.ArrivalTime, h.PrimaryId FROM Notification n "
            "JOIN NotificationHandler h ON h.RecordId = n.HandlerId "
            "WHERE n.Type='toast' AND n.Id > ? ORDER BY n.Id",
            [lastId])) {
          lastId = r['Id'] as int;
          final texts = toastTexts(_payload(r['Payload']));
          if (texts.isEmpty) continue;
          final app = r['PrimaryId'] as String;
          db.insert(app, app.split('!').last, texts.first, texts.skip(1).join('\n'),
              _fileTime(r['ArrivalTime']));
        }
        db.set('wpn_last_id', '$lastId');
      } finally {
        wpn.close();
      }
    } on Object {
      // Locked or schema changed; try again on the next tick.
    }
  });
}

String _payload(Object? v) => v is List<int> ? utf8.decode(v, allowMalformed: true) : '$v';

DateTime? _fileTime(Object? v) => v is int
    ? DateTime.fromMillisecondsSinceEpoch(v ~/ 10000 - 11644473600000)
    : null;

/// Text nodes of a toast XML payload, entities decoded.
List<String> toastTexts(String xml) => RegExp(r'<text[^>]*>([\s\S]*?)</text>')
    .allMatches(xml)
    .map((m) => m[1]!
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&amp;', '&')
        .trim())
    .where((t) => t.isNotEmpty)
    .toList();
