package com.dingo.darkroom

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File

// Darkroom's home screen widget: what's in the developer (counting down by
// itself), or the latest print (a tilted little photo; digital straight), and
// when wide enough the three cameras
// used most. The same design as the iPhone's (ios/DarkroomWidgets).
//
// The app sends what it shows (lib/core/device/widgets.dart, MainActivity
// "darkroom/widgets"): the developer's ready times, the board's count, the
// app icon picked (its rabbit or camera on the widget), the top cameras and
// a picture of each. An alarm at the next ready time redraws it while the
// app is closed. Taps open the app on a link, darkroom://open/<route>,
// which Flutter's deep linking hands to the app as a route.
class DarkroomWidget : AppWidgetProvider() {
    companion object {
        private const val PREFS = "darkroom_widget"
        private const val REFRESH = "com.dingo.darkroom.WIDGET_REFRESH"

        /// The app sent new data (MainActivity): saved, then every widget redrawn.
        fun save(context: Context, json: String, images: Map<String, ByteArray>) {
            val dir = File(context.filesDir, "widget").apply { mkdirs() }
            for ((id, bytes) in images) if (!id.startsWith("pool_")) File(dir, "$id.png").writeBytes(bytes)
            PhotoWidget.savePool(context, json, images)
            try {
                val o = JSONObject(json)
                val ids = (o.optJSONArray("cameras")?.let { a ->
                    (0 until a.length()).map { a.getJSONObject(it).optString("id") }.toSet()
                } ?: emptySet()) +
                    listOfNotNull(
                        if (o.optJSONObject("latest") != null) "__latest" else null,
                        if (o.optJSONObject("upcoming") != null) "__upcoming" else null,
                    )
                dir.listFiles()?.forEach { if (it.nameWithoutExtension !in ids) it.delete() }
            } catch (e: Exception) {
                // (kept as they were)
            }
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString("json", json).apply()
            updateAll(context)
        }

        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, DarkroomWidget::class.java))
            for (id in ids) draw(context, manager, id)
            PhotoWidget.updateAll(context)
            // the Live Update (lock screen, status bar chip) from the same data
            LiveUpdate.update(context, context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("json", null))
            schedule(context)
        }

        /// A photo for the "latest print": film tilted its own way, digital straight.
        private class Print(val file: String, val id: String, val digital: Boolean, val at: Long, val tilt: Float)

        /// The Party Roll the camera is in (or stepped out of, or waiting for):
        /// shown instead of the latest print until it ends.
        private class Party(
            val id: String, val name: String, val shots: Int, val label: String,
            val opens: String, val live: String, val starts: Long, val ends: Long,
        )

        private class Data(
            val look: String,
            val ready: List<Long>,
            val board: Int,
            val cameras: List<Pair<String, String>>,
            val latest: Print? = null,
            val upcoming: Print? = null,
            val party: Party? = null,
        )

        private fun load(context: Context): Data {
            val json = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("json", null)
                ?: return Data("classic", emptyList(), 0, emptyList())
            return try {
                val o = JSONObject(json)
                val ready = o.optJSONArray("ready")?.let { a -> (0 until a.length()).map { a.getLong(it) } } ?: emptyList()
                val cams = o.optJSONArray("cameras")?.let { a ->
                    (0 until a.length()).map { a.getJSONObject(it) }.map { it.optString("id") to it.optString("name") }
                } ?: emptyList()
                fun print(key: String, file: String) = o.optJSONObject(key)?.let {
                    Print(file, it.optString("id"), it.optBoolean("digital"), it.optLong("at"), it.optDouble("tilt", 0.0).toFloat())
                }
                val party = o.optJSONObject("party")?.let {
                    Party(
                        it.optString("id"), it.optString("name"), it.optInt("shots"), it.optString("label"),
                        it.optString("opens"), it.optString("live"), it.optLong("starts"), it.optLong("ends"),
                    )
                }
                Data(
                    o.optString("look", "classic"), ready, o.optInt("board"), cams.take(3),
                    print("latest", "__latest"), print("upcoming", "__upcoming"), party,
                )
            } catch (e: Exception) {
                Data("classic", emptyList(), 0, emptyList())
            }
        }

        private fun link(context: Context, route: String, code: Int): PendingIntent {
            // The launcher entry that's on now (the icon picked: Looks.kt).
            val intent = (context.packageManager.getLaunchIntentForPackage(context.packageName) ?: Intent())
                .setAction(Intent.ACTION_VIEW)
                .setData(Uri.parse("darkroom://open/$route"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            return PendingIntent.getActivity(
                context, code, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun mark(look: String) = when (look) {
            "eyeless" -> R.drawable.widget_mark_eyeless
            "instant" -> R.drawable.widget_mark_instant
            "lens" -> R.drawable.widget_mark_lens
            else -> R.drawable.widget_mark_classic
        }

        private fun draw(context: Context, manager: AppWidgetManager, id: Int) {
            val data = load(context)
            val wide = (manager.getAppWidgetOptions(id)?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) ?: 0) >= 250
            val views = RemoteViews(context.packageName, if (wide) R.layout.widget_medium else R.layout.widget_small)
            val now = System.currentTimeMillis()
            val pending = data.ready.filter { it > now }
            val developing = pending.size

            views.setImageViewResource(R.id.mark, mark(data.look))
            // In a Party Roll: a yellow PARTY ROLL wordmark and tag, and its
            // numbers where the latest print would be.
            val party = data.party?.takeIf { now < it.ends }
            views.setTextViewText(R.id.wordmark, if (party != null) "PARTY ROLL" else "DARKROOM")
            views.setTextColor(R.id.wordmark, if (party != null) Color.rgb(242, 193, 78) else Color.rgb(255, 90, 79))
            views.setViewVisibility(R.id.partyTag, if (party != null) View.VISIBLE else View.GONE)
            // Nothing developing: the latest print (the last one out of the
            // developer, else the newest before it); none ever: a nudge.
            val print = if (developing > 0 || party != null) null
            else listOfNotNull(data.latest, data.upcoming).filter { it.at <= now }.maxByOrNull { it.at }
            val printBitmap = print?.let { printBitmap(context, File(File(context.filesDir, "widget"), "${it.file}.png"), it) }
            views.setViewVisibility(R.id.printBox, if (printBitmap != null) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.countBox, if (printBitmap != null) View.GONE else View.VISIBLE)
            views.setViewVisibility(R.id.spacer, if (printBitmap != null) View.GONE else View.VISIBLE)
            if (printBitmap != null && print != null) {
                views.setImageViewBitmap(R.id.print, printBitmap)
                views.setTextViewText(R.id.printCaption, caption(print, now))
            }
            if (developing > 0) {
                views.setViewVisibility(R.id.count, View.VISIBLE)
                views.setViewVisibility(R.id.label, View.VISIBLE)
                views.setTextViewText(R.id.count, developing.toString())
                views.setTextViewText(R.id.label, if (developing == 1) "photo developing" else "photos developing")
                val next = pending.minOrNull()!!
                views.setChronometer(R.id.next, SystemClock.elapsedRealtime() + (next - now), "Next ready in %s", true)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) views.setChronometerCountDown(R.id.next, true)
                views.setViewVisibility(R.id.next, View.VISIBLE)
                views.setViewVisibility(R.id.idle, View.GONE)
            } else if (party != null) {
                val open = now >= party.starts
                views.setViewVisibility(R.id.count, if (open) View.VISIBLE else View.GONE)
                views.setTextViewText(R.id.count, party.shots.toString())
                views.setViewVisibility(R.id.label, if (open) View.VISIBLE else View.GONE)
                views.setTextViewText(R.id.label, party.label)
                views.setChronometer(R.id.next, SystemClock.elapsedRealtime(), null, false)
                views.setViewVisibility(R.id.next, View.GONE)
                views.setViewVisibility(R.id.idle, View.VISIBLE)
                views.setTextViewText(R.id.idle, party.name + "\n" + (if (open) party.live else party.opens))
            } else {
                views.setViewVisibility(R.id.count, View.GONE)
                views.setViewVisibility(R.id.label, View.GONE)
                views.setChronometer(R.id.next, SystemClock.elapsedRealtime(), null, false)
                views.setViewVisibility(R.id.next, View.GONE)
                views.setViewVisibility(R.id.idle, View.VISIBLE)
                views.setTextViewText(R.id.idle, "Nothing taken yet. Start shooting now!")
            }
            // Developing: the Corkboard. The latest print: that print (film, on
            // the Corkboard) or photo (digital, in Darkroom 98). Nothing at
            // all: just the app.
            val tap = when {
                developing > 0 -> "corkboard"
                party != null -> "partyinfo/" + party.id
                printBitmap != null && print != null -> (if (print.digital) "photo/" else "print/") + print.id
                else -> ""
            }
            views.setOnClickPendingIntent(R.id.root, link(context, tap, 1))
            // the DARKROOM mark: just the app, as its icon opens it
            views.setOnClickPendingIntent(R.id.header, link(context, "", 3))

            if (wide) {
                val tiles = listOf(
                    Triple(R.id.tile1, R.id.img1, R.id.name1),
                    Triple(R.id.tile2, R.id.img2, R.id.name2),
                    Triple(R.id.tile3, R.id.img3, R.id.name3),
                )
                val dir = File(context.filesDir, "widget")
                views.setViewVisibility(R.id.tiles, if (data.cameras.isEmpty()) View.GONE else View.VISIBLE)
                views.setViewVisibility(R.id.empty, if (data.cameras.isEmpty()) View.VISIBLE else View.GONE)
                views.setOnClickPendingIntent(R.id.empty, link(context, "", 2))
                for ((i, ids) in tiles.withIndex()) {
                    val (tile, img, name) = ids
                    val cam = data.cameras.getOrNull(i)
                    if (cam == null) {
                        views.setViewVisibility(tile, View.INVISIBLE)
                        continue
                    }
                    views.setViewVisibility(tile, View.VISIBLE)
                    views.setTextViewText(name, cam.second)
                    val file = File(dir, "${cam.first}.png")
                    val bitmap = if (file.exists()) BitmapFactory.decodeFile(file.path) else null
                    if (bitmap != null) views.setImageViewBitmap(img, bitmap)
                    else views.setImageViewResource(img, mark(data.look))
                    views.setOnClickPendingIntent(tile, link(context, "camera/${cam.first}", 10 + i))
                }
            }
            manager.updateAppWidget(id, views)
        }

        /// "Developed 2 hours ago" / "Took 3 days ago".
        private fun caption(p: Print, now: Long): String {
            val minutes = ((now - p.at) / 60000).toInt()
            val ago = when {
                minutes < 1 -> "just now"
                minutes < 60 -> if (minutes == 1) "1 minute ago" else "$minutes minutes ago"
                minutes < 24 * 60 -> (minutes / 60).let { if (it == 1) "1 hour ago" else "$it hours ago" }
                else -> (minutes / (24 * 60)).let { if (it == 1) "1 day ago" else "$it days ago" }
            }
            return (if (p.digital) "Took " else "Developed ") + ago
        }

        /// The photo as a little print: a white border, a soft shadow, and its
        /// own slight tilt (widgets can't turn a picture themselves).
        private fun printBitmap(context: Context, file: File, p: Print): Bitmap? {
            val photo = (if (file.exists()) BitmapFactory.decodeFile(file.path) else null) ?: return null
            val d = context.resources.displayMetrics.density
            val maxW = 120 * d
            val maxH = 92 * d
            val border = 4 * d
            val scale = minOf((maxW - 2 * border) / photo.width, (maxH - 2 * border) / photo.height)
            val w = photo.width * scale + 2 * border
            val h = photo.height * scale + 2 * border
            val pad = 10 * d
            val out = Bitmap.createBitmap((w + 2 * pad).toInt(), (h + 2 * pad).toInt(), Bitmap.Config.ARGB_8888)
            val c = Canvas(out)
            c.rotate(p.tilt, out.width / 2f, out.height / 2f)
            val card = RectF(pad, pad, pad + w, pad + h)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            paint.color = Color.rgb(244, 239, 230)
            paint.setShadowLayer(3 * d, 0f, 2 * d, Color.argb(128, 0, 0, 0))
            c.drawRoundRect(card, 3 * d, 3 * d, paint)
            paint.clearShadowLayer()
            c.drawBitmap(photo, null, RectF(card.left + border, card.top + border, card.right - border, card.bottom - border), paint)
            photo.recycle()
            return out
        }

        /// Redraw when the next print is ready (the count goes down then), or
        /// in half an hour (the latest print's "2 hours ago").
        private fun schedule(context: Context) {
            val now = System.currentTimeMillis()
            val data = load(context)
            // (and when a Party Roll opens or ends: its numbers show, then go)
            val times = data.ready + listOfNotNull(data.party?.starts, data.party?.ends)
            var next = times.filter { it > now }.minOrNull() ?: (now + 30 * 60 * 1000L)
            // (a Live Update up: its bar and chip move on each minute)
            val json = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("json", null)
            if (LiveUpdate.active(json, now)) next = minOf(next, now + 60_000L)
            val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = PendingIntent.getBroadcast(
                context, 0,
                Intent(context, DarkroomWidget::class.java).setAction(REFRESH),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            alarms.cancel(intent)
            // (inexact: Android may batch it by a minute or so, which is fine)
            alarms.set(AlarmManager.RTC, next + 1000, intent)
        }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) draw(context, manager, id)
        schedule(context)
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        draw(context, manager, id)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == REFRESH) updateAll(context)
    }
}
