package com.dingo.darkroom

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File

// Darkroom's home screen widget: what's in the developer (counting down by
// itself), or what's on the board, and when wide enough the three cameras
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
            for ((id, bytes) in images) File(dir, "$id.png").writeBytes(bytes)
            try {
                val ids = JSONObject(json).optJSONArray("cameras")?.let { a ->
                    (0 until a.length()).map { a.getJSONObject(it).optString("id") }.toSet()
                } ?: emptySet()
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
            schedule(context)
        }

        private class Data(
            val look: String,
            val ready: List<Long>,
            val board: Int,
            val cameras: List<Pair<String, String>>,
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
                Data(o.optString("look", "classic"), ready, o.optInt("board"), cams.take(3))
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
            val board = data.board + data.ready.count { it <= now }

            views.setImageViewResource(R.id.mark, mark(data.look))
            if (developing > 0) {
                views.setTextViewText(R.id.count, developing.toString())
                views.setTextViewText(R.id.label, if (developing == 1) "photo developing" else "photos developing")
                val next = pending.minOrNull()!!
                views.setChronometer(R.id.next, SystemClock.elapsedRealtime() + (next - now), "Next ready in %s", true)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) views.setChronometerCountDown(R.id.next, true)
                views.setViewVisibility(R.id.next, View.VISIBLE)
                views.setViewVisibility(R.id.idle, View.GONE)
            } else {
                views.setTextViewText(R.id.count, board.toString())
                views.setTextViewText(R.id.label, if (board == 1) "print on the board" else "prints on the board")
                views.setChronometer(R.id.next, SystemClock.elapsedRealtime(), null, false)
                views.setViewVisibility(R.id.next, View.GONE)
                views.setViewVisibility(R.id.idle, View.VISIBLE)
            }
            views.setOnClickPendingIntent(R.id.root, link(context, "corkboard", 1))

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

        /// Redraw when the next print is ready (the count goes down then).
        private fun schedule(context: Context) {
            val next = load(context).ready.filter { it > System.currentTimeMillis() }.minOrNull()
            val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = PendingIntent.getBroadcast(
                context, 0,
                Intent(context, DarkroomWidget::class.java).setAction(REFRESH),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            alarms.cancel(intent)
            // (inexact: Android may batch it by a minute or so, which is fine)
            if (next != null) alarms.set(AlarmManager.RTC, next + 1000, intent)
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
