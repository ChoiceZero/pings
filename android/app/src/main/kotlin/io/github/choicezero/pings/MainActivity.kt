package io.github.choicezero.pings

import android.annotation.SuppressLint
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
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
                        "battery" to getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName),
                        "shizuku" to shizukuState(),
                    )
                )
                "openListener" -> start(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)).also { result.success(null) }
                "openBattery" -> start(
                    Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName"))
                ).also { result.success(null) }
                "openAppInfo" -> start(
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                ).also { result.success(null) }
                "openApp" -> result.success(
                    packageManager.getLaunchIntentForPackage(call.arguments as String)
                        ?.let { start(it).isSuccess } ?: false
                )
                "shizukuGrant" -> Thread { // shell commands block; keep them off the UI thread
                    val r = runCatching { shizukuGrant() }.getOrElse { "error: ${it.message}" }
                    runOnUiThread { result.success(r) }
                }.start()
                else -> result.notImplemented()
            }
        }
    }

    private fun start(i: Intent) = runCatching { startActivity(i) }

    // Asks NotificationManagerService directly: the secure setting lags behind a Shizuku grant.
    private fun listenerEnabled() = if (Build.VERSION.SDK_INT >= 27) {
        getSystemService(NotificationManager::class.java).isNotificationListenerAccessGranted(listener)
    } else {
        Settings.Secure.getString(contentResolver, "enabled_notification_listeners")
            ?.split(':')?.any { ComponentName.unflattenFromString(it) == listener } == true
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
