import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

/// One notification row. The Android listener writes the same schema natively
/// (see NotifListener.kt), so keep both in sync.
class Ping {
  Ping(this.id, this.app, this.appName, this.title, this.body, this.time);
  final int id;
  final String app, appName, title, body;
  final DateTime time;
}

const schema = '''
CREATE TABLE IF NOT EXISTS notifications(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  app TEXT NOT NULL, app_name TEXT NOT NULL,
  title TEXT NOT NULL, body TEXT NOT NULL, time INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS notifications_time ON notifications(time);
CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS excluded(app TEXT PRIMARY KEY);
-- Copies kept for good: retention and "Clear history" never touch them. UI only.
CREATE TABLE IF NOT EXISTS archive(
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  app TEXT NOT NULL, app_name TEXT NOT NULL,
  title TEXT NOT NULL, body TEXT NOT NULL, time INTEGER NOT NULL,
  UNIQUE(app, time, title, body));
''';

String _table(bool archive) => archive ? 'archive' : 'notifications';

class Db {
  Db(String path) : _db = sqlite3.open(path) {
    _db.execute('PRAGMA journal_mode=WAL; PRAGMA busy_timeout=3000;');
    _db.execute(schema);
    prune();
  }
  final Database _db;

  String? get(String key) {
    final r = _db.select('SELECT value FROM settings WHERE key=?', [key]);
    return r.isEmpty ? null : r.first['value'] as String;
  }

  void set(String key, String value) => _db.execute(
      'INSERT OR REPLACE INTO settings(key, value) VALUES(?, ?)', [key, value]);

  /// Retention in days; 0 keeps everything.
  int get retentionDays => int.tryParse(get('retention_days') ?? '') ?? 30;

  /// Android: notification links and "Open app" go to the matching screen of their app.
  bool get directOpen => get('direct_open') != '0';

  void prune() {
    final days = retentionDays;
    if (days <= 0) return;
    final cutoff = DateTime.now().subtract(Duration(days: days));
    _db.execute('DELETE FROM notifications WHERE time < ?',
        [cutoff.millisecondsSinceEpoch]);
  }

  /// Returns false when the app is excluded or the ping repeats the last one.
  bool insert(String app, String appName, String title, String body,
      [DateTime? time]) {
    if (isExcluded(app) || (title.isEmpty && body.isEmpty)) return false;
    final last = _db.select(
        'SELECT title, body FROM notifications WHERE app=? ORDER BY id DESC LIMIT 1',
        [app]);
    if (last.isNotEmpty &&
        last.first['title'] == title &&
        last.first['body'] == body) {
      return false;
    }
    _db.execute(
        'INSERT INTO notifications(app, app_name, title, body, time) VALUES(?,?,?,?,?)',
        [app, appName, title, body, (time ?? DateTime.now()).millisecondsSinceEpoch]);
    return true;
  }

  int get lastId =>
      _db.select('SELECT COALESCE(MAX(id), 0) AS m FROM notifications').first['m']
          as int;

  // shortcut: loads at most `limit` rows, add paging if users keep >5k pings.
  /// Newest first, from the history or the [archive]. Optional [app] and [from] (inclusive) to [to] (exclusive) filters.
  List<Ping> list(
      {String query = '',
      String? app,
      DateTime? from,
      DateTime? to,
      int limit = 5000,
      bool archive = false}) {
    final q = '%$query%';
    return _db
        .select(
            'SELECT * FROM ${_table(archive)} WHERE (title LIKE ?1 OR body LIKE ?1 OR app_name LIKE ?1) '
            'AND (?3 IS NULL OR app = ?3) AND (?4 IS NULL OR time >= ?4) AND (?5 IS NULL OR time < ?5) '
            'ORDER BY time DESC LIMIT ?2',
            [q, limit, app, from?.millisecondsSinceEpoch, to?.millisecondsSinceEpoch])
        .map((r) => Ping(r['id'] as int, r['app'] as String,
            r['app_name'] as String, r['title'] as String, r['body'] as String,
            DateTime.fromMillisecondsSinceEpoch(r['time'] as int)))
        .toList();
  }

  void delete(int id) => _db.execute('DELETE FROM notifications WHERE id=?', [id]);
  void clear() => _db.execute('DELETE FROM notifications');

  static const _same = 'app=? AND time=? AND title=? AND body=?';
  List<Object> _key(Ping p) => [p.app, p.time.millisecondsSinceEpoch, p.title, p.body];

  bool isArchived(Ping p) =>
      _db.select('SELECT 1 FROM archive WHERE $_same', _key(p)).isNotEmpty;

  void archive(Ping p) => _db.execute(
      'INSERT OR IGNORE INTO archive(app, app_name, title, body, time) VALUES(?,?,?,?,?)',
      [p.app, p.appName, p.title, p.body, p.time.millisecondsSinceEpoch]);

  void unarchive(Ping p) => _db.execute('DELETE FROM archive WHERE $_same', _key(p));

  /// Every app ever seen (in the history or the [archive]) or excluded: (app, name, count).
  List<(String, String, int)> apps({bool archive = false}) => _db
      .select('SELECT app, COALESCE(MAX(CASE WHEN id IS NOT NULL THEN app_name END), app) AS name, '
          'COUNT(id) AS n FROM '
          '(SELECT app, app_name, id FROM ${_table(archive)} UNION ALL SELECT app, app, NULL FROM excluded) '
          'GROUP BY app ORDER BY n DESC, name')
      .map((r) => (r['app'] as String, r['name'] as String, r['n'] as int))
      .toList();

  bool isExcluded(String app) =>
      _db.select('SELECT 1 FROM excluded WHERE app=?', [app]).isNotEmpty;

  void setExcluded(String app, bool excluded) => _db.execute(
      excluded
          ? 'INSERT OR IGNORE INTO excluded(app) VALUES(?)'
          : 'DELETE FROM excluded WHERE app=?',
      [app]);

  /// Ping counts for the last [days] days, oldest first.
  List<int> perDay(int days) {
    final today = DateTime.now();
    final start = DateTime(today.year, today.month, today.day - days + 1);
    final counts = List.filled(days, 0);
    for (final r in _db.select(
        'SELECT time FROM notifications WHERE time >= ?',
        [start.millisecondsSinceEpoch])) {
      final t = DateTime.fromMillisecondsSinceEpoch(r['time'] as int);
      // Calendar-day diff, safe across DST changes.
      final i = DateTime.utc(t.year, t.month, t.day)
          .difference(DateTime.utc(start.year, start.month, start.day))
          .inDays;
      if (i >= 0 && i < days) counts[i]++;
    }
    return counts;
  }

  /// Ping counts per hour of day (0-23), all time.
  List<int> perHour() {
    final counts = List.filled(24, 0);
    for (final r in _db.select('SELECT time FROM notifications')) {
      counts[DateTime.fromMillisecondsSinceEpoch(r['time'] as int).hour]++;
    }
    return counts;
  }

  /// History, archive and exclusions as JSON (see [importJson]).
  String exportJson() => const JsonEncoder.withIndent(' ').convert({
        'app': 'pings',
        'version': 1,
        'notifications': _exportRows('notifications'),
        'archive': _exportRows('archive'),
        'excluded': [
          for (final r in _db.select('SELECT app FROM excluded')) r['app'],
        ],
      });

  List<Map<String, Object?>> _exportRows(String table) => [
        for (final r in _db.select(
            'SELECT app, app_name, title, body, time FROM $table ORDER BY time'))
          {
            'app': r['app'],
            'appName': r['app_name'],
            'title': r['title'],
            'body': r['body'],
            'time': r['time'],
          },
      ];

  static List<List<Object?>> _importRows(List<Object?> list) => [
        for (final n in list)
          if (n is Map &&
              n['app'] is String &&
              n['appName'] is String &&
              n['title'] is String &&
              n['body'] is String &&
              n['time'] is int &&
              // DateTime's range; anything else would break every later read. Not abs():
              // int64 min stays negative.
              (n['time'] as int) >= -8640000000000000 &&
              (n['time'] as int) <= 8640000000000000)
            [n['app'], n['appName'], n['title'], n['body'], n['time']]
          else
            throw const FormatException('Bad notification entry'),
      ];

  /// Merges an [exportJson] file; skips rows already saved. Returns notifications added.
  /// Throws [FormatException] on anything that is not a Pings export.
  int importJson(String json) {
    final data = jsonDecode(json);
    if (data is! Map || data['app'] != 'pings' || data['notifications'] is! List) {
      throw const FormatException('Not a Pings export');
    }
    final rows = _importRows(data['notifications'] as List);
    // Absent in exports made before the archive existed.
    final archived = _importRows(data['archive'] is List ? data['archive'] as List : const []);
    // A set, so a notification restored to both history and archive counts once.
    final added = <String>{};
    final days = retentionDays;
    final cutoff = days > 0
        ? DateTime.now().subtract(Duration(days: days)).millisecondsSinceEpoch
        : null;
    // IMMEDIATE: take the write lock up front so the listener can't invalidate our snapshot.
    _db.execute('BEGIN IMMEDIATE');
    try {
      for (final r in rows) {
        if (cutoff != null && (r[4] as int) < cutoff) continue; // retention would prune it
        if (_db.select(
            'SELECT 1 FROM notifications WHERE app=? AND time=? AND title=? AND body=?',
            [r[0], r[4], r[2], r[3]]).isNotEmpty) {
          continue;
        }
        _db.execute(
            'INSERT INTO notifications(app, app_name, title, body, time) VALUES(?,?,?,?,?)', r);
        added.add(jsonEncode(r));
      }
      for (final r in archived) {
        _db.execute(
            'INSERT OR IGNORE INTO archive(app, app_name, title, body, time) VALUES(?,?,?,?,?)', r);
        if (_db.updatedRows > 0) added.add(jsonEncode(r));
      }
      for (final a in data['excluded'] is List ? data['excluded'] as List : const []) {
        if (a is String) setExcluded(a, true);
      }
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
    return added.length;
  }
}
