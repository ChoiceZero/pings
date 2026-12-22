package io.github.choicezero.pings

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.pm.ApplicationInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.database.sqlite.SQLiteDatabase
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import java.io.File
import java.util.concurrent.Executors

/**
 * Saves every posted notification to the same SQLite file the Flutter UI reads (lib/db.dart).
 * Runs in its own process (see manifest): two SQLite libraries in one process break file locks.
 */
class NotifListener : NotificationListenerService() {
    private val db by lazy { open(this) }
    private val names = HashMap<String, String>()

    // DB writes and icon drawing run here, off the main thread: a slow disk or a full
    // shade on connect would otherwise freeze the listener until Android kills it.
    private val worker = Executors.newSingleThreadExecutor()

    // runCatching: a callback that lands after onDestroy finds the worker shut down.
    private fun bg(task: () -> Unit) = runCatching { worker.execute(task) }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        bg { save(sbn, backlog = false) }
    }

    // Saves what is already in the shade: on first grant, and after a reboot or app update.
    override fun onListenerConnected() {
        connectedFile(this).createNewFile()
        bg {
            if (setting("keepalive") == "1") keepAlive()
            runCatching { activeNotifications }.getOrNull()?.forEach { save(it, backlog = true) }
        }
    }

    // Android drops the binding when it kills the process or the listener misbehaves; ask it back.
    override fun onListenerDisconnected() {
        connectedFile(this).delete()
        requestRebind(ComponentName(this, NotifListener::class.java))
    }

    override fun onDestroy() {
        connectedFile(this).delete()
        worker.shutdown()
        super.onDestroy()
    }

    private fun setting(key: String) = runCatching {
        db.rawQuery("SELECT value FROM settings WHERE key=?", arrayOf(key))
            .use { if (it.moveToFirst()) it.getString(0) else null }
    }.getOrNull()

    /** The optional silent notification: a foreground service is the last process Android kills. */
    private fun keepAlive() = runCatching {
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel("listener", "Background capture", NotificationManager.IMPORTANCE_MIN)
                    .apply { setShowBadge(false) }
            )
            Notification.Builder(this, "listener")
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setPriority(Notification.PRIORITY_MIN)
        }
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE
        )
        val n = builder
            .setSmallIcon(R.drawable.ic_launcher_monochrome)
            .setContentTitle("Saving notifications")
            .setContentIntent(open)
            .setOngoing(true)
            .build()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(1, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(1, n)
        }
    }

    // Whole body guarded: reading extras unparcels them, and a notification carrying a
    // class we can't load throws BadParcelableException, which used to crash the listener.
    private fun save(sbn: StatusBarNotification, backlog: Boolean) {
        runCatching {
            val n = sbn.notification
            // Ongoing (media, downloads) and group summaries repeat what other pings already say.
            if (n.flags and (Notification.FLAG_ONGOING_EVENT or Notification.FLAG_GROUP_SUMMARY) != 0) return@runCatching
            val e = n.extras
            val title = e.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
            val body = (e.getCharSequence(Notification.EXTRA_BIG_TEXT)
                ?: e.getCharSequence(Notification.EXTRA_TEXT))?.toString().orEmpty()
            val app = sbn.packageName
            val name = names.getOrPut(app) {
                // The poster's ApplicationInfo rides in the extras, so no package-visibility query is needed.
                @Suppress("DEPRECATION")
                runCatching {
                    val info = e.getParcelable<ApplicationInfo>("android.appInfo")
                        ?: packageManager.getApplicationInfo(app, 0)
                    // shortcut: icon saved once per listener process; a changed app icon shows after a restart.
                    saveIcon(app, info)
                    packageManager.getApplicationLabel(info).toString()
                }.getOrDefault(app)
            }
            val row = insert(db, app, name, title, body, sbn.postTime, backlog) ?: return@runCatching
            n.contentIntent?.let { synchronized(taps) { taps[listOf(app, row, title, body)] = it } }
        }
    }

    /** Caches the app icon as files/icons/<package>.png for the Flutter UI (lib/ui.dart). */
    private fun saveIcon(app: String, info: ApplicationInfo) = runCatching {
        val icon = packageManager.getApplicationIcon(info)
        val bmp = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
        icon.setBounds(0, 0, 96, 96)
        icon.draw(Canvas(bmp))
        val dir = File(filesDir, "icons").apply { mkdirs() }
        val tmp = File(dir, "$app.tmp")
        tmp.outputStream().use { bmp.compress(Bitmap.CompressFormat.PNG, 100, it) }
        tmp.renameTo(File(dir, "$app.png")) // atomic: the UI never reads half a file
    }

    companion object {
        // shortcut: tap actions live in this process's memory, as Android can't store a PendingIntent.
        // After a restart only notifications still in the shade get theirs back.
        private val taps = object : LinkedHashMap<List<Any>, PendingIntent>(16, 0.75f, true) {
            override fun removeEldestEntry(eldest: MutableMap.MutableEntry<List<Any>, PendingIntent>) = size > 500
        }

        /** What pressing the saved notification would have run, if still known. */
        fun tap(app: String, time: Long, title: String, body: String) =
            synchronized(taps) { taps[listOf(app, time, title, body)] }

        /** Exists while Android has the listener connected; MainActivity reads it for the status. */
        fun connectedFile(ctx: Context) = File(ctx.filesDir, "listener.connected")

        fun open(ctx: Context): SQLiteDatabase =
            SQLiteDatabase.openOrCreateDatabase(File(ctx.filesDir, "pings.db"), null).apply {
                enableWriteAheadLogging()
                // Same schema as lib/db.dart.
                execSQL("CREATE TABLE IF NOT EXISTS notifications(id INTEGER PRIMARY KEY AUTOINCREMENT, app TEXT NOT NULL, app_name TEXT NOT NULL, title TEXT NOT NULL, body TEXT NOT NULL, time INTEGER NOT NULL)")
                execSQL("CREATE INDEX IF NOT EXISTS notifications_time ON notifications(time)")
                execSQL("CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY, value TEXT NOT NULL)")
                execSQL("CREATE TABLE IF NOT EXISTS excluded(app TEXT PRIMARY KEY)")
            }

        /**
         * Mirrors Db.insert in lib/db.dart: skips excluded apps, empty and repeated pings.
         * [backlog] also skips a ping saved before (same app, time and text), so reconnects add no copies.
         * Returns the time of the row that holds this ping, or null when it is not kept.
         */
        fun insert(db: SQLiteDatabase, app: String, name: String, title: String, body: String, time: Long, backlog: Boolean = false): Long? {
            if (title.isEmpty() && body.isEmpty()) return null
            if (db.rawQuery("SELECT 1 FROM excluded WHERE app=?", arrayOf(app)).use { it.moveToFirst() }) return null
            // The exact row first: an older ping still in the shade keeps its own, not the latest one's.
            if (backlog && db.rawQuery(
                    "SELECT 1 FROM notifications WHERE app=? AND time=? AND title=? AND body=?",
                    arrayOf(app, time.toString(), title, body)
                ).use { it.moveToFirst() }) return time
            val repeated = db.rawQuery(
                "SELECT title, body, time FROM notifications WHERE app=? ORDER BY id DESC LIMIT 1", arrayOf(app)
            ).use { if (it.moveToFirst() && it.getString(0) == title && it.getString(1) == body) it.getLong(2) else null }
            // A backlog repeat older than the latest row is not that row: claim none, or it gets the wrong tap action.
            if (repeated != null) return repeated.takeIf { !backlog || it <= time }
            db.execSQL(
                "INSERT INTO notifications(app, app_name, title, body, time) VALUES(?,?,?,?,?)",
                arrayOf<Any>(app, name, title, body, time)
            )
            val days = db.rawQuery("SELECT value FROM settings WHERE key='retention_days'", null)
                .use { if (it.moveToFirst()) it.getString(0).toIntOrNull() else null } ?: 30
            if (days > 0) {
                db.execSQL("DELETE FROM notifications WHERE time < ?", arrayOf<Any>(System.currentTimeMillis() - days * 86_400_000L))
            }
            return time
        }
    }
}

/** Hands MainActivity a tap action. Runs in the listener process, which holds them (see manifest). */
class TapProvider : ContentProvider() {
    override fun call(method: String, arg: String?, extras: Bundle?) = Bundle().apply {
        val e = extras ?: return@apply
        putParcelable(
            "tap",
            NotifListener.tap(
                e.getString("app").orEmpty(), e.getLong("time"), e.getString("title").orEmpty(), e.getString("body").orEmpty()
            )
        )
    }

    override fun onCreate() = true
    override fun query(uri: Uri, projection: Array<String>?, selection: String?, args: Array<String>?, sort: String?) = null
    override fun getType(uri: Uri): String? = null
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, args: Array<String>?) = 0
    override fun update(uri: Uri, values: ContentValues?, selection: String?, args: Array<String>?) = 0
}
