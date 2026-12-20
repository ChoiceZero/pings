import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:sqlite3/sqlite3.dart';

import 'db.dart';
import 'main.dart';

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

Process? _monitor;

/// Stops desktop capture before Pings quits from background mode.
void stopDesktopCapture() => _monitor?.kill();

Future<void> _linux(Db db) async {
  try {
    // shortcut: if Pings is killed, dbus-monitor lingers until the next Notify hits
    // its closed stdout (SIGPIPE). Use a D-Bus client library if that ever matters.
    final p = _monitor = await Process.start('dbus-monitor', [
      '--session',
      "type='method_call',interface='org.freedesktop.Notifications',member='Notify'"
    ]);
    final parser = DbusNotifyParser((app, icon, title, body) {
      if (app == appId) return; // our own "still running" notice
      if (db.insert(app, app, title, body)) {
        final home = Platform.environment['HOME'] ?? '';
        final src = linuxIconPath(icon, app, home);
        if (src != null) _cacheIcon(app, (out) => File(src).copy(out));
      }
    });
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
  final void Function(String app, String icon, String title, String body) onNotify;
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
      onNotify(a[0].isEmpty ? 'unknown' : a[0], a[2], a[3], a[4]);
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
          final payload = _payload(r['Payload']);
          if (db.insert(app, app.split('!').last, texts.first, texts.skip(1).join('\n'),
              _fileTime(r['ArrivalTime']))) {
            final src = windowsIconSource(payload, app, Platform.environment);
            if (src != null) _cacheIcon(app, (out) => _windowsIconToPng(src, out));
          }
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

final _iconTried = <String>{};

/// Writes an app's icon once per run to [iconFile], via a temp file so the UI never
/// reads half of it. Failures just leave the shaped-initial avatar.
Future<void> _cacheIcon(String app, Future<void> Function(String out) write) async {
  final dest = iconFile(app);
  if (!_iconTried.add(app) || dest.existsSync()) return;
  try {
    await dest.parent.create(recursive: true);
    final tmp = '${dest.path}.tmp';
    await write(tmp);
    await File(tmp).rename(dest.path);
  } on Object {
    // No icon for this app.
  }
}

// shortcut: PNG only (SVG-only icon themes give no icon); add an SVG decoder if users miss them.
/// A PNG for a Notify call's app_icon (path, file:// URI or theme name), else looked up by app name.
String? linuxIconPath(String icon, String app, String home, {bool Function(String)? exists}) {
  final ok = exists ?? (String p) => File(p).existsSync();
  // Theme and app-name icons first: Electron apps and browsers send per-message
  // avatars as a file path, which would otherwise stick as the app's icon.
  final names = {icon, app.toLowerCase(), app.toLowerCase().replaceAll(' ', '-')}
    ..removeWhere((n) => n.isEmpty || n.contains('/') || n.startsWith('file:'));
  const sizes = ['64x64', '48x48', '128x128', '96x96', '256x256', '32x32'];
  final bases = [
    '$home/.local/share/icons',
    '$home/.local/share/flatpak/exports/share/icons',
    '/var/lib/flatpak/exports/share/icons',
    '/usr/share/icons',
  ];
  for (final n in names) {
    for (final b in bases) {
      for (final s in sizes) {
        if (ok('$b/hicolor/$s/apps/$n.png')) return '$b/hicolor/$s/apps/$n.png';
      }
    }
    if (ok('/usr/share/pixmaps/$n.png')) return '/usr/share/pixmaps/$n.png';
  }
  final uri = icon.startsWith('file:') ? Uri.tryParse(icon) : null;
  final direct = uri == null ? icon : (uri.host.isEmpty ? Uri.decodeFull(uri.path) : '');
  return direct.startsWith('/') && direct.endsWith('.png') && ok(direct) ? direct : null;
}

const _knownFolders = {
  '{6D809377-6AF0-444B-8957-A3773F02200E}': 'ProgramW6432',
  '{7C5A40EF-A0FB-4BFC-874A-C0F2E0B9FA8E}': 'ProgramFiles(x86)',
  '{F1B32785-6FBA-4FCF-9D55-7B8E7F157091}': 'LOCALAPPDATA',
  '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}': 'SystemRoot', // + \System32 below
  '{F38BF404-1D43-42F2-9305-67DE0B28FC23}': 'SystemRoot',
};

// Local drive paths only: opening a UNC path would leak the user's NTLM credentials.
final _localDrive = RegExp(r'^[A-Za-z]:\\');

// shortcut: Store (MSIX) and custom-AUMID (Squirrel) apps without a toast logo get no icon;
// read their AppxManifest / shortcut if users miss them.
/// A local image from the toast's appLogoOverride, else the .exe behind a Win32 AUMID
/// such as `{6D809377-...}\App\app.exe`. Only the AUMID can yield an .exe.
String? windowsIconSource(String payload, String aumid, Map<String, String> env) {
  for (final tag in RegExp(r'<image\b[^>]*>').allMatches(payload)) {
    if (!tag[0]!.contains('appLogoOverride')) continue;
    final raw = RegExp(r'''src=["']([^"']+)["']''').firstMatch(tag[0]!)?[1];
    if (raw == null) continue;
    final src = raw.replaceAll('&amp;', '&');
    final uri = src.startsWith('file:') ? Uri.tryParse(src) : null;
    final path = uri == null
        ? src
        : uri.host.isEmpty
            ? Uri.decodeFull(uri.path).replaceFirst('/', '').replaceAll('/', r'\')
            : '';
    if (_localDrive.hasMatch(path) &&
        RegExp(r'\.(png|jpe?g|gif|bmp)$', caseSensitive: false).hasMatch(path)) {
      return path;
    }
  }
  final m = RegExp(r'^(\{[0-9A-Fa-f-]+\})\\(.+\.exe)$', caseSensitive: false).firstMatch(aumid);
  if (m != null) {
    final guid = m[1]!.toUpperCase();
    final root = env[_knownFolders[guid]];
    if (root == null) return null;
    final sys = guid == '{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}' ? r'\System32' : '';
    return '$root$sys\\${m[2]}';
  }
  return _localDrive.hasMatch(aumid) && aumid.toLowerCase().endsWith('.exe') ? aumid : null;
}

Future<void> _windowsIconToPng(String src, String out) async {
  if (!src.toLowerCase().endsWith('.exe')) {
    await File(src).copy(out); // toast logos are png/jpg/...; Image.file sniffs the format
    return;
  }
  // Paths go in as environment variables, never into the script text: they come
  // from other apps' notifications and PowerShell has many quote characters.
  final r = await Process.run(
    'powershell',
    [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      r'Add-Type -AssemblyName System.Drawing; '
          r'[System.Drawing.Icon]::ExtractAssociatedIcon($env:PINGS_SRC).ToBitmap()'
          r'.Save($env:PINGS_OUT, [System.Drawing.Imaging.ImageFormat]::Png)',
    ],
    environment: {'PINGS_SRC': src, 'PINGS_OUT': out},
  );
  if (r.exitCode != 0) throw ProcessException('powershell', [], '${r.stderr}', r.exitCode);
}
