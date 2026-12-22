<div align="center">

<img src="assets/icon.svg" width="112" height="112" alt="Pings logo">

# Pings

**Every notification, saved.** A light, local-only notification history for Android, Linux and Windows, built with Material 3 Expressive.

[![CI](https://github.com/ChoiceZero/pings/actions/workflows/ci.yml/badge.svg)](https://github.com/ChoiceZero/pings/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/ChoiceZero/pings?include_prereleases&sort=semver)](https://github.com/ChoiceZero/pings/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-16a34a)](LICENSE)

<img src="docs/history.png" width="200" alt="History"> <img src="docs/sheet.png" width="200" alt="Notification details"> <img src="docs/stats.png" width="200" alt="Statistics"> <img src="docs/settings.png" width="200" alt="Settings">

</div>

## Features

- **Setup** on first start walks you through the permissions Pings needs
- **History** of every notification, grouped by day, with app icons, search, copy and swipe to delete
- **Already there**: on Android, notifications still in the shade when Pings gets access are saved too
- **Filter** by app and by date range
- **Open links** found in a notification, or jump to the app that sent it. On Android both go to the matching screen: links open in their app, and **Open app** does what tapping the notification would (turn off in Settings for an in-app browser tab and the app's home screen)
- **Keep for** 1 day, a week, 30 or 90 days, a year, or forever
- **Archive** the ones that matter: they stay in their own tab, whatever the retention setting or "Clear history"
- **Exclude apps** you don't care about
- **Statistics**: totals, the last 7 days, busiest hours, top apps
- **Export, import and clear** your history as a JSON file
- **Material 3 Expressive**: shape-morphing accents, spring motion, a floating pill navigation bar, light and dark themes, wallpaper colors or 8 seed colors
- **Private**: no account, no analytics, no network; nothing leaves your device ([privacy](PRIVACY.md))

## Install

Download the latest build from [Releases](https://github.com/ChoiceZero/pings/releases):

| Platform | File | How notifications are captured |
| --- | --- | --- |
| Android 7+ | `pings-*-android-arm64-v8a.apk` (most phones), `armeabi-v7a`, `x86_64` | A `NotificationListenerService` in its own light process, even when the app is closed |
| Linux x64 | `pings-*-linux-x64.tar.gz` | Listens to `org.freedesktop.Notifications` on the session D-Bus (needs `dbus-monitor`) while Pings runs |
| Windows x64 | `pings-*-windows-x64.zip` | Reads the Windows notification database while Pings runs (experimental) |

On Linux, extract the tarball anywhere and run `pings`. On first start it adds itself to your app menu (`~/.local/share/applications`) so the window gets its icon on Wayland.

### Installing the APK on Android

Opening the APK from a browser or file manager may show **"App blocked to protect your device"** with only an **OK** button.
That is Google Play Protect's fraud protection: it blocks sideloaded apps that ask for notification access, whatever the app does.
Pings needs that access to work, so install it one of these ways instead:

**With a computer (adb)**

1. On the phone, enable **Developer options** (tap **Build number** 7 times), then **USB debugging**.
2. Connect the phone by USB and accept the prompt on the phone.
3. Run `adb install pings-*-android-arm64-v8a.apk`.

To skip the cable on Android 11+, use **Wireless debugging → Pair device with pairing code**, then `adb pair <ip:port>` and `adb connect <ip:port>` before `adb install`.

**With Shizuku (no computer once Shizuku runs)**

1. Start [Shizuku](https://shizuku.rikka.app/).
2. Open the APK with an installer that can use Shizuku, such as [InstallerX Revived](https://github.com/wxxsfxyzm/InstallerX-Revived), and pick Shizuku as the install method.

**By pausing Play Protect**

1. Open **Play Store → profile picture → Play Protect → ⚙** and turn off **Scan apps with Play Protect**.
2. Install the APK.
3. Turn **Scan apps with Play Protect** back on.

Updates of a signed release install over the previous one; they may need the same steps.

### Android setup

Open **Settings → Permissions** in Pings and grant:

1. **Notification access**: required to save notifications.
2. **No battery optimization**: keeps Pings alive in the background.

On Android 13+ a sideloaded app may first need **App info → ⋮ → Allow restricted settings**.
With [Shizuku](https://shizuku.rikka.app/) running, **Grant everything with Shizuku** does all of it in one tap.

## Build

Needs [Flutter](https://flutter.dev) 3.50+.

```sh
flutter test
flutter build apk --split-per-abi   # or: flutter build linux / windows
```

## Releasing

Push a tag: `v1.2.0` publishes a release, `v1.2.0-beta.1` (any `-` suffix) a prerelease.
Running the **Release** workflow by hand on `main` publishes a prerelease of that commit.

APKs are signed with the release key from the `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS` and `KEY_PASSWORD` secrets (a debug key only if they are missing, e.g. in forks).
Release certificate SHA-256: `BE:8A:06:E7:DD:DF:36:54:5A:42:92:5D:72:80:A3:2F:5D:D7:B1:3B:D9:64:A9:A4:ED:16:F1:A2:B8:90:85:92`.
Upgrading from a debug-signed build needs a one-time reinstall: export your history in Settings → Data, uninstall, install the new APK, then import.

## Support

Found a bug or have an idea? [Open an issue](https://github.com/ChoiceZero/pings/issues).
Like Pings? [Sponsor the developer](https://github.com/sponsors/ChoiceZero).

## License

[MIT](LICENSE) © ChoiceZero · [Privacy](PRIVACY.md)
