package io.github.choicezero.pings

import android.Manifest
import android.annotation.SuppressLint
import android.app.ActivityManager
import android.app.ActivityOptions
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.service.notification.NotificationListenerService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import rikka.shizuku.Shizuku

class MainActivity : FlutterActivity() {
    private val listener get() = ComponentName(this, NotifListener::class.java)

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "pings").setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> result.success(
                    mapOf(
                        "listener" to listenerEnabled(),
                        "running" to listenerRunning(),
                        "battery" to getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName),
                        "shizuku" to shizukuState(),
                    )
                )
                "restartListener" -> restartListener().also { result.success(null) }
                "requestNotifications" -> {
                    if (Build.VERSION.SDK_INT >= 33) requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 2)
                    result.success(null)
                }
                "openListener" -> start(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)).also { result.success(null) }
                "openBattery" -> start(
                    Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName"))
                ).also { result.success(null) }
                "openAppInfo" -> start(
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                ).also { result.success(null) }
                "openApp" -> {
                    val app = call.argument<String>("app")!!
                    val tapped = call.argument<Boolean>("direct") == true &&
                        sendTap(
                            app, call.argument<Number>("time")!!.toLong(),
                            call.argument<String>("title")!!, call.argument<String>("body")!!
                        )
                    result.success(
                        tapped || packageManager.getLaunchIntentForPackage(app)?.let { start(it).isSuccess } ?: false
                    )
                }
                "openLink" -> {
                    val url = call.argument<String>("url")!!
                    result.success(if (call.argument<Boolean>("direct") == true) openInApp(url) else openInBrowserTab(url))
                }
                "shizukuGrant" -> Thread { // shell commands block; keep them off the UI thread
                    val r = runCatching { shizukuGrant() }.getOrElse { "error: ${it.message}" }
                    runOnUiThread { result.success(r) }
                }.start()
                else -> result.notImplemented()
            }
        }
    }

    private fun start(i: Intent) = runCatching { startActivity(i) }

    /** Runs the notification's own tap action; false when it is gone or cancelled. */
    private fun sendTap(app: String, time: Long, title: String, body: String) = runCatching {
        val key = Bundle().apply {
            putString("app", app)
            putLong("time", time)
            putString("title", title)
            putString("body", body)
        }
        @Suppress("DEPRECATION")
        val tap = contentResolver.call(Uri.parse("content://$packageName.taps"), "tap", null, key)
            ?.getParcelable<PendingIntent>("tap")
        // Android 14+ blocks the target's activity start unless the visible sender lends its right.
        @Suppress("DEPRECATION")
        val options = if (Build.VERSION.SDK_INT >= 34) {
            ActivityOptions.makeBasic()
                .setPendingIntentBackgroundActivityStartMode(ActivityOptions.MODE_BACKGROUND_ACTIVITY_START_ALLOWED)
                .toBundle()
        } else {
            null
        }
        tap?.send(this, 0, null, null, null, null, options) != null
    }.getOrDefault(false)

    /** Opens a web link in an installed app that claims it; false when only a browser would. */
    private fun openInApp(url: String) = Build.VERSION.SDK_INT >= 30 && start(
        Intent(Intent.ACTION_VIEW, Uri.parse(url))
            .addCategory(Intent.CATEGORY_BROWSABLE)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REQUIRE_NON_BROWSER)
    ).isSuccess

    /** A Custom Tab pinned to the default browser: unpinned, Android hands app links to their app. */
    private fun openInBrowserTab(url: String): Boolean {
        val probe = Intent(Intent.ACTION_VIEW, Uri.parse("http://")).addCategory(Intent.CATEGORY_BROWSABLE)
        val browsers = packageManager.queryIntentActivities(probe, PackageManager.MATCH_ALL)
            .map { it.activityInfo.packageName }
        // With no default set this resolves to Android's chooser, which is no browser: take any real one.
        val preferred = packageManager.resolveActivity(probe, PackageManager.MATCH_DEFAULT_ONLY)?.activityInfo?.packageName
        val browser = preferred?.takeIf { it in browsers } ?: browsers.firstOrNull() ?: return false
        val session = Bundle().apply { putBinder("android.support.customtabs.extra.SESSION", null) }
        return start(Intent(Intent.ACTION_VIEW, Uri.parse(url)).setPackage(browser).putExtras(session)).isSuccess
    }

    // Asks NotificationManagerService directly: the secure setting lags behind a Shizuku grant.
    private fun listenerEnabled() = if (Build.VERSION.SDK_INT >= 27) {
        getSystemService(NotificationManager::class.java).isNotificationListenerAccessGranted(listener)
    } else {
        Settings.Secure.getString(contentResolver, "enabled_notification_listeners")
            ?.split(':')?.any { ComponentName.unflattenFromString(it) == listener } == true
    }

    private val listenerProcess get() = getSystemService(ActivityManager::class.java)
        .runningAppProcesses?.firstOrNull { it.processName == "$packageName:listener" }

    /** Connected to Android and its process still alive (a killed process leaves the marker file behind). */
    private fun listenerRunning() = NotifListener.connectedFile(this).exists() && listenerProcess != null

    /**
     * Manual restart for a listener that stopped or misbehaves: unbind it, kill its process,
     * then bind it again. Re-enabling the component is what makes Android rebind reliably.
     */
    private fun restartListener() {
        val off = PackageManager.COMPONENT_ENABLED_STATE_DISABLED
        val on = PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
        packageManager.setComponentEnabledSetting(listener, off, PackageManager.DONT_KILL_APP)
        listenerProcess?.let { android.os.Process.killProcess(it.pid) }
        NotifListener.connectedFile(this).delete()
        packageManager.setComponentEnabledSetting(listener, on, PackageManager.DONT_KILL_APP)
        NotificationListenerService.requestRebind(listener)
    }

    /** "missing" (not running), "denied" (needs our permission) or "granted". */
    private fun shizukuState() = when {
        !Shizuku.pingBinder() -> "missing"
        Shizuku.isPreV11() -> "missing"
        Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED -> "granted"
        else -> "denied"
    }

    /** Grants notification access and background/battery exemptions through Shizuku's shell. */
    private fun shizukuGrant(): String {
        when (shizukuState()) {
            "missing" -> return "missing"
            "denied" -> {
                Shizuku.requestPermission(1)
                return "requested"
            }
        }
        val pkg = packageName
        val failed = listOf(
            "cmd notification allow_listener ${listener.flattenToString()}",
            "dumpsys deviceidle whitelist +$pkg",
            "cmd appops set $pkg RUN_IN_BACKGROUND allow",
            "cmd appops set $pkg RUN_ANY_IN_BACKGROUND allow",
        ).filter { shell(it) != 0 }
        return if (failed.isEmpty()) "granted" else "failed: ${failed.joinToString()}"
    }

    // Shizuku 13 hides newProcess; it still exists and is the documented way to run one-off shell commands.
    @SuppressLint("PrivateApi")
    private fun shell(cmd: String): Int {
        val m = Shizuku::class.java.getDeclaredMethod(
            "newProcess", Array<String>::class.java, Array<String>::class.java, String::class.java
        ).apply { isAccessible = true }
        val p = m.invoke(null, arrayOf("sh", "-c", cmd), null, null) as Process
        return p.waitFor()
    }
}
