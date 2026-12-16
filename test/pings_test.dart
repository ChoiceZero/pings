import 'package:flutter_test/flutter_test.dart';
import 'package:pings/capture.dart';
import 'package:pings/db.dart';
import 'package:pings/history.dart';

void main() {
  test('db skips excluded, empty and repeated pings; prunes old ones', () {
    final db = Db(':memory:');
    expect(db.insert('a', 'A', 'hi', 'there'), isTrue);
    expect(db.insert('a', 'A', 'hi', 'there'), isFalse, reason: 'repeat');
    expect(db.insert('a', 'A', '', ''), isFalse, reason: 'empty');
    db.setExcluded('b', true);
    expect(db.insert('b', 'B', 'x', 'y'), isFalse, reason: 'excluded');
    expect(db.apps().map((a) => (a.$1, a.$3)), [('a', 1), ('b', 0)]);

    db.insert('a', 'A', 'old', '', DateTime.now().subtract(const Duration(days: 40)));
    expect(db.perDay(7).last, 1);
    db.prune(); // default retention 30 days
    expect(db.list().map((p) => p.title), ['hi']);
    db.set('retention_days', '0');
    db.insert('a', 'A', 'older', '', DateTime(2000));
    db.prune();
    expect(db.list().length, 2);
  });

  test('dbus-monitor Notify parsing, incl. multi-line body', () {
    final got = <List<String>>[];
    final p = DbusNotifyParser((a, i, t, b) => got.add([a, i, t, b]));
    const out = '''
signal time=1 sender=org.freedesktop.DBus -> destination=:1.9 path=/x; interface=x; member=NameAcquired
   string ":1.9"
method call time=2 sender=:1.5 -> destination=:1.2 serial=7 path=/org/freedesktop/Notifications; interface=org.freedesktop.Notifications; member=Notify
   string "notify-send"
   uint32 0
   string ""
   string "Hello"
   string "line one
line two"
   array [
   ]
   int32 -1
method call time=3 sender=:1.5 -> destination=:1.2 serial=8 path=/org/freedesktop/Notifications; interface=org.freedesktop.Notifications; member=Notify
   string "Firefox"
   uint32 3
   string "icon"
   string "Title"
   string ""
   array [
''';
    out.split('\n').forEach(p.add);
    expect(got, [
      ['notify-send', '', 'Hello', 'line one\nline two'],
      ['Firefox', 'icon', 'Title', ''],
    ]);
  });

  test('toast XML text extraction', () {
    expect(
        toastTexts('<toast><visual><binding template="ToastGeneric">'
            '<text id="1">Mail &amp; more</text><text>Body</text><text></text>'
            '</binding></visual></toast>'),
        ['Mail & more', 'Body']);
  });

  test('groupByDay: header per day, positions within the day', () {
    final now = DateTime.now();
    Ping at(int dayOffset) => Ping(0, 'a', 'A', 't', 'b', DateTime(now.year, now.month, now.day + dayOffset, 12));
    final rows = groupByDay([at(0), at(0), at(-1)]);
    expect(rows.map((r) => r.header ?? '${r.i}/${r.n}'), ['Today', '0/2', '1/2', 'Yesterday', '0/1']);
  });

  test('export/import round trip merges without duplicates', () {
    final a = Db(':memory:');
    a.insert('x', 'X', 'hi', 'there', DateTime.now());
    a.setExcluded('spam', true);
    final json = a.exportJson();

    final b = Db(':memory:');
    expect(b.importJson(json), 1);
    expect(b.importJson(json), 0, reason: 'second import adds nothing');
    expect(b.list().single.title, 'hi');
    expect(b.isExcluded('spam'), isTrue);
    expect(() => b.importJson('{"foo": 1}'), throwsFormatException);
    expect(() => b.importJson('{"app":"pings","notifications":[{"app":1}]}'), throwsFormatException);
    expect(
        () => b.importJson('{"app":"pings","notifications":[{"app":"a","appName":"A","title":"t","body":"b","time":9000000000000000}]}'),
        throwsFormatException);
    // Rows the retention setting would prune are skipped, not counted.
    expect(b.importJson('{"app":"pings","notifications":[{"app":"a","appName":"A","title":"t","body":"b","time":0}]}'), 0);
  });

  test('findLinks trims punctuation and dedupes', () {
    expect(findLinks('See https://a.dev/x?y=1. Or (http://b.io/p), again https://a.dev/x?y=1!'),
        ['https://a.dev/x?y=1', 'http://b.io/p']);
    expect(findLinks('no links here'), isEmpty);
    expect(findLinks('broken http://[x and https://.'), isEmpty);
  });

  test('linuxIconPath: path, theme name, app-name fallback, PNG only', () {
    final files = {
      '/opt/app/logo.png',
      '/opt/app/logo.svg',
      '/home/u/.local/share/icons/hicolor/48x48/apps/firefox.png',
      '/usr/share/pixmaps/telegram-desktop.png',
    };
    String? find(String icon, String app) => linuxIconPath(icon, app, '/home/u', exists: files.contains);
    expect(find('/opt/app/logo.png', 'X'), '/opt/app/logo.png');
    expect(find('file:///opt/app/logo.png', 'X'), '/opt/app/logo.png');
    expect(find('/opt/app/logo.svg', 'X'), isNull);
    expect(find('firefox', 'X'), '/home/u/.local/share/icons/hicolor/48x48/apps/firefox.png');
    expect(find('', 'Firefox'), '/home/u/.local/share/icons/hicolor/48x48/apps/firefox.png');
    expect(find('', 'Telegram Desktop'), '/usr/share/pixmaps/telegram-desktop.png');
    expect(find('', 'nothing'), isNull);
  });

  test('windowsIconSource: toast logo, Win32 AUMID exe, else null', () {
    const env = {'ProgramW6432': r'C:\Program Files', 'SystemRoot': r'C:\Windows'};
    expect(
        windowsIconSource('<toast><visual><binding><image src="file:///C:/Users/u/logo.png" placement="appLogoOverride"/>'
            '</binding></visual></toast>', 'App', env),
        r'C:\Users\u\logo.png');
    expect(windowsIconSource('', r'{6D809377-6AF0-444B-8957-A3773F02200E}\Discord\Discord.exe', env),
        r'C:\Program Files\Discord\Discord.exe');
    expect(windowsIconSource('', r'{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\cmd.exe', env),
        r'C:\Windows\System32\cmd.exe');
    expect(windowsIconSource('', 'Microsoft.WindowsStore_8wekyb3d8bbwe!App', env), isNull);
  });
}
