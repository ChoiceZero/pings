package io.github.choicezero.pings

import android.app.Notification
import android.content.Context
import android.content.pm.ApplicationInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.database.sqlite.SQLiteDatabase
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import java.io.File

/**
 * Saves every posted notification to the same SQLite file the Flutter UI reads (lib/db.dart).
 * Runs in its own process (see manifest): two SQLite libraries in one process break file locks.
 */
class NotifListener : NotificationListenerService() {
    private val db by lazy { open(this) }
    private val names = HashMap<String, String>()

    override fun onNotificationPosted(sbn: StatusBarNotification) = save(sbn, backlog = false)

    // Saves what is already in the shade: on first grant, and after a reboot or app update.
    override fun onListenerConnected() {
        runCatching { activeNotifications }.getOrNull()?.forEach { save(it, backlog = true) }
    }

    private fun save(sbn: StatusBarNotification, backlog: Boolean) {
        val n = sbn.notification
        // Ongoing (media, downloads) and group summaries repeat what other pings already say.
        if (n.flags and (Notification.FLAG_ONGOING_EVENT or Notification.FLAG_GROUP_SUMMARY) != 0) return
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
        runCatching { insert(db, app, name, title, body, sbn.postTime, backlog) }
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
         */
        fun insert(db: SQLiteDatabase, app: String, name: String, title: String, body: String, time: Long, backlog: Boolean = false) {
            if (title.isEmpty() && body.isEmpty()) return
            if (db.rawQuery("SELECT 1 FROM excluded WHERE app=?", arrayOf(app)).use { it.moveToFirst() }) return
            val repeat = db.rawQuery(
                "SELECT title, body FROM notifications WHERE app=? ORDER BY id DESC LIMIT 1", arrayOf(app)
            ).use { it.moveToFirst() && it.getString(0) == title && it.getString(1) == body }
            if (repeat) return
            if (backlog && db.rawQuery(
                    "SELECT 1 FROM notifications WHERE app=? AND time=? AND title=? AND body=?",
                    arrayOf(app, time.toString(), title, body)
                ).use { it.moveToFirst() }) return
            db.execSQL(
                "INSERT INTO notifications(app, app_name, title, body, time) VALUES(?,?,?,?,?)",
                arrayOf<Any>(app, name, title, body, time)
            )
            val days = db.rawQuery("SELECT value FROM settings WHERE key='retention_days'", null)
                .use { if (it.moveToFirst()) it.getString(0).toIntOrNull() else null } ?: 30
            if (days > 0) {
                db.execSQL("DELETE FROM notifications WHERE time < ?", arrayOf<Any>(System.currentTimeMillis() - days * 86_400_000L))
            }
        }
    }
}
