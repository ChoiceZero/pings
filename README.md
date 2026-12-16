<img src="assets/icon.svg" width="64" height="64" alt="">

# Pings

A light notification history for Android, Linux and Windows. Material 3, local-only.

<img src="docs/history.png" width="240" alt="History"> <img src="docs/stats.png" width="240" alt="Statistics"> <img src="docs/settings.png" width="240" alt="Settings">

## Features

- Saves every notification, with its time, and keeps it for as long as you choose (1 day to forever)
- Search, copy, swipe to delete
- Exclude apps
- Statistics: totals, last 7 days, by hour, top apps
- Light/dark theme, wallpaper colors or a color of your choice
- Android: grant notification access and battery exemption in one tap with [Shizuku](https://shizuku.rikka.app/)

## Platforms

| Platform | How notifications are captured |
| --- | --- |
| Android | `NotificationListenerService`, in its own light process, even when the app is closed |
| Linux | Listens to `org.freedesktop.Notifications` on the session D-Bus (needs `dbus-monitor`) while Pings runs |
| Windows | Reads the Windows notification database while Pings runs (experimental) |

### Android setup

Open **Settings → Permissions** and grant **Notification access** and **No battery optimization**.
On Android 13+ a sideloaded app may need **App info → ⋮ → Allow restricted settings** first,
or use **Grant everything with Shizuku**.

## Download

Get the APK, Linux tarball or Windows zip from [Releases](https://github.com/ChoiceZero/pings/releases).

## Build

```sh
flutter test
flutter build apk --split-per-abi   # or: linux, windows
```

## Releasing

Push a tag: `v1.2.0` publishes a release, `v1.2.0-beta.1` a prerelease.
Running the **Release** workflow by hand publishes a prerelease of the current commit.
Set `KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS` and `KEY_PASSWORD` secrets to sign the APKs; without them they are signed with a debug key.

## License

[MIT](LICENSE) · [Privacy](PRIVACY.md)
