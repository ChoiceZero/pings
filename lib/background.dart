import 'dart:io';

import 'package:flutter/services.dart';

import 'capture.dart';
import 'main.dart';

/// Desktop background mode, served by the native runners (linux/runner/my_application.cc,
/// windows/runner/flutter_window.cpp): closing hides the window and capture keeps running.
const _window = MethodChannel('pings/window');

bool get backgroundOn => db.get('background') == '1';
bool get backgroundNotify => db.get('background_notify') != '0';
bool get autostartOn => db.get('autostart') == '1';

/// Sends the current settings to the runner; call after changing them.
Future<void> applyBackground() =>
    _window.invokeMethod('configure', {'hide': backgroundOn, 'notify': backgroundNotify});

/// Stops capture and closes Pings for real, even in background mode.
Future<void> quitApp() async {
  stopDesktopCapture();
  await _window.invokeMethod('quit');
}

/// Starts Pings hidden at login (`--background`), or stops doing so.
Future<void> setAutostart(bool on) async {
  final exe = Platform.resolvedExecutable;
  if (Platform.isLinux) {
    final env = Platform.environment;
    final xdg = env['XDG_CONFIG_HOME'] ?? '';
    final file = File('${xdg.isNotEmpty ? xdg : '${env['HOME']}/.config'}/autostart/$appId.desktop');
    if (on) {
      await file.parent.create(recursive: true);
      await file.writeAsString(desktopEntry(exe, args: ' --background'));
    } else if (await file.exists()) {
      await file.delete();
    }
  } else if (Platform.isWindows) {
    // The command goes in as an environment variable, never into the script text.
    final r = await Process.run('powershell', [
      '-NoProfile',
      '-NonInteractive',
      '-Command',
      on
          ? r'Set-ItemProperty -Path HKCU:\Software\Microsoft\Windows\CurrentVersion\Run -Name Pings -Value $env:PINGS_CMD'
          : r'Remove-ItemProperty -Path HKCU:\Software\Microsoft\Windows\CurrentVersion\Run -Name Pings -ErrorAction SilentlyContinue',
    ], environment: {'PINGS_CMD': '"$exe" --background'});
    if (r.exitCode != 0) throw ProcessException('powershell', [], '${r.stderr}', r.exitCode);
  }
  db.set('autostart', on ? '1' : '0');
}
