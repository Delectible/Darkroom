package com.dingo.darkroom

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.text.TextPaint
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import java.io.File
import kotlin.math.ceil
import org.json.JSONObject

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

        /// The Live Update's bar moving on (the notification only, no widget redrawn).
        private const val LIVE_TICK = "com.dingo.darkroom.LIVE_TICK"

        /// Redraws the Live Update and books its next tick (LiveUpdate.nextTick).
        /// Not a wake-up alarm: with the screen off nothing runs; it catches
        /// up when the phone wakes. Booked a few seconds ahead at most, so
        /// Android's leeway on an inexact alarm (up to ~3/4 of the wait) stays
        /// small: the old once-a-minute redraw could come ~45 s late.
        fun tickLive(context: Context) {
            val json = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("json", null)
            LiveUpdate.update(context, json)
            val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = PendingIntent.getBroadcast(
                context, 1,
                Intent(context, DarkroomWidget::class.java).setAction(LIVE_TICK),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            alarms.cancel(intent)
            val at = LiveUpdate.nextTick(json, System.currentTimeMillis(), tickAllowance(context)) ?: return
            // Not a wake-up alarm: with the screen off it waits, and goes off
            // the moment the screen comes on (the bar is right when looked at).
            // Exact when "Alarms & reminders" is allowed; otherwise Android may
            // run it up to 3/4 of the wait late (not under 10 s).
            try {
                if (Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()) {
                    alarms.setExact(AlarmManager.RTC, at + 300, intent)
                } else {
                    alarms.set(AlarmManager.RTC, at + 300, intent)
                }
            } catch (e: SecurityException) {
                alarms.set(AlarmManager.RTC, at + 300, intent)
            }
        }

        /// The shortest gap between bar steps Android will honour (ms). Alarms
        /// are rationed by how recently the app was used: no limit while it's
        /// "active" (used in about the last hour), then 10 an hour, 2, 1.
        /// Asking more often only makes every step late.
        private fun tickAllowance(context: Context): Long {
            if (Build.VERSION.SDK_INT < 28) return 5_000L
            val usage = context.getSystemService(android.app.usage.UsageStatsManager::class.java) ?: return 5_000L
            val bucket = try {
                usage.appStandbyBucket
            } catch (e: Exception) {
                return 5_000L
            }
            return when {
                bucket <= android.app.usage.UsageStatsManager.STANDBY_BUCKET_ACTIVE -> 5_000L
                bucket <= android.app.usage.UsageStatsManager.STANDBY_BUCKET_WORKING_SET -> 6 * 60_000L
                bucket <= android.app.usage.UsageStatsManager.STANDBY_BUCKET_FREQUENT -> 30 * 60_000L
                else -> 60 * 60_000L
            }
        }

        /// The app sent new data (MainActivity): saved, then every widget redrawn.
        fun save(context: Context, json: String, images: Map<String, ByteArray>) {
            val dir = File(context.filesDir, "widget").apply { mkdirs() }
            for ((id, bytes) in images) if (!id.startsWith("pool_")) File(dir, "$id.png").writeBytes(bytes)
            PhotoWidget.savePool(context, json, images)
            try {
                val o = JSONObject(json)
                fun idsOf(a: org.json.JSONArray?) = a?.let { (0 until it.length()).map { i -> it.getJSONObject(i).optString("id") } } ?: emptyList()
                val ids = (idsOf(o.optJSONArray("cameras")) + idsOf(o.optJSONArray("recent")) +
                    idsOf(o.optJSONObject("party")?.optJSONArray("cameras"))).toSet() +
                    listOfNotNull(
                        if (o.optJSONObject("latest") != null) "__latest" else null,
                        if (o.optJSONObject("upcoming") != null) "__upcoming" else null,
                    ) + (1..(o.optJSONArray("stack")?.length() ?: 0)).map { "__stack$it" }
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
            tickLive(context)
            schedule(context)
        }

        /// A photo for the "latest print": film tilted its own way, digital straight.
        private class Print(val file: String, val id: String, val digital: Boolean, val at: Long, val tilt: Float)

        /// The Party Roll the camera is in (or stepped out of, or waiting for):
        /// shown instead of the latest print until it ends.
        private class Party(
            val id: String, val name: String, val shots: Int, val label: String,
            val opens: String, val live: String, val starts: Long, val ends: Long,
            val mine: Int = 0, val inParty: Boolean = false,
            val ready: List<Long> = emptyList(), val cameras: List<Pair<String, String>> = emptyList(),
        )

        private class Data(
            val look: String,
            val ready: List<Long>,
            val board: Int,
            val cameras: List<Pair<String, String>>,
            val recent: List<Pair<String, String>> = emptyList(),
            val latest: Print? = null,
            /// A couple of the prints before the latest (stacked behind it).
            val stack: List<Print> = emptyList(),
            val upcoming: Print? = null,
            val party: Party? = null,
            /// The big widget's stats (value, what it is).
            val stats: List<Pair<String, String>> = emptyList(),
        )

        private fun load(context: Context): Data {
            val json = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString("json", null)
                ?: return Data("classic", emptyList(), 0, emptyList())
            return try {
                val o = JSONObject(json)
                val ready = o.optJSONArray("ready")?.let { a -> (0 until a.length()).map { a.getLong(it) } } ?: emptyList()
                fun camsOf(a: org.json.JSONArray?) = a?.let {
                    (0 until it.length()).map { i -> it.getJSONObject(i) }.map { c -> c.optString("id") to c.optString("name") }
                }?.take(3) ?: emptyList()
                val cams = camsOf(o.optJSONArray("cameras"))
                fun print(key: String, file: String) = o.optJSONObject(key)?.let {
                    Print(file, it.optString("id"), it.optBoolean("digital"), it.optLong("at"), it.optDouble("tilt", 0.0).toFloat())
                }
                val party = o.optJSONObject("party")?.let {
                    Party(
                        it.optString("id"), it.optString("name"), it.optInt("shots"), it.optString("label"),
                        it.optString("opens"), it.optString("live"), it.optLong("starts"), it.optLong("ends"),
                        it.optInt("mine"), it.optBoolean("inParty"),
                        it.optJSONArray("ready")?.let { a -> (0 until a.length()).map { i -> a.getLong(i) } } ?: emptyList(),
                        camsOf(it.optJSONArray("cameras")),
                    )
                }
                Data(
                    o.optString("look", "classic"), ready, o.optInt("board"), cams, camsOf(o.optJSONArray("recent")),
                    print("latest", "__latest"),
                    o.optJSONArray("stack")?.let { a ->
                        (0 until a.length()).map { i ->
                            val it = a.getJSONObject(i)
                            Print("__stack${i + 1}", it.optString("id"), it.optBoolean("digital"), it.optLong("at"), it.optDouble("tilt", 0.0).toFloat())
                        }
                    } ?: emptyList(),
                    print("upcoming", "__upcoming"), party,
                    o.optJSONArray("stats")?.let { a ->
                        (0 until a.length()).map { i -> a.getJSONObject(i).let { it.optString("value") to it.optString("label") } }
                    } ?: emptyList(),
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

        /// Each widget's settings (DarkroomWidgetSettings): show a Party Roll
        /// while at one; which cameras ("used", "recent", "none"); with nothing
        /// developing, the latest print or the board's count ("print", "board").
        class Options(val party: Boolean, val cameras: String, val idle: String)

        fun options(context: Context, id: Int): Options {
            val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            return Options(
                p.getBoolean("w$id.party", true),
                p.getString("w$id.cameras", "used") ?: "used",
                p.getString("w$id.idle", "print") ?: "print",
            )
        }

        /// How much height the count box has under the header (dp), and how
        /// tall its lines are drawn: the widget's real size (portrait: min
        /// width x max height; landscape: max width x min height), the
        /// layout's padding and header, the fonts and the font size setting.
        private class Fit(val context: Context, large: Boolean, wide: Boolean, wDp: Int, size: Bundle?) {
            private val dm = context.resources.displayMetrics
            val room: Float
            private val widthDp: Float

            init {
                val land = context.resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
                val h = size?.getInt(if (land) AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT else AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT) ?: 0
                val w = if (land) size?.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH) ?: wDp else wDp
                // (the layouts: widget_layouts.py)
                room = if (h <= 0) Float.MAX_VALUE else when {
                    large -> h - 28f - 20f - 142f
                    wide -> h - 28f - 20f
                    else -> h - 32f - 28f
                }
                widthDp = when {
                    large -> 130f
                    wide -> 120f
                    else -> (w - 32f).coerceAtLeast(40f)
                }
            }

            private fun paint(sp: Float, number: Boolean) = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, sp, dm)
                typeface = if (Build.VERSION.SDK_INT >= 26) {
                    try {
                        context.resources.getFont(if (number) R.font.barlow_condensed_semibold else R.font.barlow_semicondensed_medium)
                    } catch (e: Exception) {
                        Typeface.DEFAULT
                    }
                } else if (number) Typeface.create("sans-serif-condensed", Typeface.NORMAL) else Typeface.DEFAULT
            }

            /** The big number (no font padding). */
            fun number(sp: Float): Float {
                val m = paint(sp, true).fontMetrics
                return (m.descent - m.ascent) / dm.density
            }

            /** A line of body text, wrapped to at most [lines] lines. */
            fun text(s: String, sp: Float, lines: Int = 1): Float {
                val p = paint(sp, false)
                val m = p.fontMetrics
                val n = if (lines <= 1) 1 else ceil(p.measureText(s) * 1.1f / (widthDp * dm.density)).toInt().coerceIn(1, lines)
                return (m.bottom - m.top) * n / dm.density
            }
        }

        fun redraw(context: Context, id: Int) = draw(context, AppWidgetManager.getInstance(context), id)

        private fun draw(context: Context, manager: AppWidgetManager, id: Int) {
            val data = load(context)
            val opt = options(context, id)
            val size = manager.getAppWidgetOptions(id)
            val wDp = size?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) ?: 0
            val hDp = size?.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT) ?: 0
            val wide = wDp >= 250
            // (big and roughly square: stats and the camera band underneath)
            val large = wide && hDp >= 250
            val views = RemoteViews(
                context.packageName,
                if (large) R.layout.widget_large else if (wide) R.layout.widget_medium else R.layout.widget_small,
            )
            val now = System.currentTimeMillis()
            // In a Party Roll (and the setting on): while in it and shooting,
            // its own shots developing stand in for one's own.
            val party = data.party?.takeIf { opt.party && now < it.ends }
            val inParty = party?.inParty == true
            val pending = (if (inParty) party!!.ready else data.ready).filter { it > now }
            val developing = pending.size
            val showParty = party != null && (inParty || developing == 0)

            views.setImageViewResource(R.id.mark, mark(data.look))
            views.setTextViewText(R.id.wordmark, if (showParty) "PARTY ROLL" else "DARKROOM")
            views.setTextColor(R.id.wordmark, if (showParty) Color.rgb(242, 193, 78) else Color.rgb(255, 90, 79))
            views.setViewVisibility(R.id.partyTag, if (showParty) View.VISIBLE else View.GONE)
            // Nothing developing: the latest print (the last one out of the
            // developer, else the newest before it), or the board's count.
            val print = if (developing > 0 || showParty || opt.idle != "print") null
            else listOfNotNull(data.latest, data.upcoming).filter { it.at <= now }.maxByOrNull { it.at }
            // (the prints before it, stacked behind: the last one out goes
            // behind once the next takes its place; only as many as there are)
            val behind = if (print == null) emptyList() else
                (listOfNotNull(data.latest) + data.stack).filter { it.id != print.id && it.at <= now }.take(2)
            val printBitmap = print?.let { printBitmap(context, it, behind) }
            views.setViewVisibility(R.id.printBox, if (printBitmap != null) View.VISIBLE else View.GONE)
            views.setViewVisibility(R.id.countBox, if (printBitmap != null) View.GONE else View.VISIBLE)
            views.setViewVisibility(R.id.spacer, if (printBitmap != null) View.GONE else View.VISIBLE)
            if (printBitmap != null && print != null) {
                views.setImageViewBitmap(R.id.print, printBitmap)
                views.setTextViewText(R.id.printCaption, caption(print, now))
            }
            fun line(v: Int, text: String?) {
                views.setViewVisibility(v, if (text == null) View.GONE else View.VISIBLE)
                if (text != null) views.setTextViewText(v, text)
            }
            // The big number: a roll up to the new one when it changes. The
            // same number again (the widget is redrawn often): both sides get
            // it and the flipper isn't touched, as telling it a side, even the
            // one it shows, replays the roll (the number blinked on redraws).
            fun count(n: Int?) {
                views.setViewVisibility(R.id.countFlip, if (n == null) View.GONE else View.VISIBLE)
                if (n == null) return
                val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                val was = prefs.getInt("w$id.count", -1)
                val side = prefs.getInt("w$id.countSide", 0)
                if (was < 0 || was == n) {
                    views.setTextViewText(R.id.count0, n.toString())
                    views.setTextViewText(R.id.count1, n.toString())
                    if (was < 0) prefs.edit().putInt("w$id.count", n).apply()
                    return
                }
                val to = 1 - side
                views.setTextViewText(if (side == 0) R.id.count0 else R.id.count1, was.toString())
                views.setTextViewText(if (to == 0) R.id.count0 else R.id.count1, n.toString())
                views.setDisplayedChild(R.id.countFlip, to)
                prefs.edit().putInt("w$id.count", n).putInt("w$id.countSide", to).apply()
            }
            fun countdown(prefix: String?) {
                if (prefix == null || pending.isEmpty()) {
                    views.setChronometer(R.id.next, SystemClock.elapsedRealtime(), null, false)
                    views.setViewVisibility(R.id.next, View.GONE)
                    return
                }
                val next = pending.minOrNull()!!
                views.setChronometer(R.id.next, SystemClock.elapsedRealtime() + (next - now), "$prefix%s", true)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) views.setChronometerCountDown(R.id.next, true)
                views.setViewVisibility(R.id.next, View.VISIBLE)
            }
            if (showParty && party != null) {
                // One big number (the party's photos), "photos · 2 yours"
                // under it, then the party's name and its hours, each on one
                // line: the name and then the hours drop out when the widget
                // is too short for them (measured: the fonts as drawn, the
                // widget's real height), so nothing runs off the bottom.
                val open = now >= party.starts
                count(if (open) party.shots else null)
                val photos = if (party.shots == 1) "photo" else "photos"
                val label = if (!open) null else if (party.mine > 0) "$photos · ${party.mine} yours" else photos
                line(R.id.label, label)
                val dev = if (inParty && developing > 0) "$developing developing · " else null
                countdown(dev)
                line(R.id.idle, null)
                val hours = if (open) party.live else party.opens
                val fit = Fit(context, large, wide, wDp, size)
                var room = fit.room - 4f
                if (open) room -= fit.number(if (large || wide) 50f else 56f) + fit.text(label!!, 14f, 2)
                if (dev != null && pending.isNotEmpty()) room -= 4f + fit.text("$dev 00:00", 12f)
                val hoursH = 2f + fit.text(hours, 12f)
                val nameH = 6f + fit.text(party.name, 13f)
                val showName = room >= hoursH + nameH
                line(R.id.partyName, if (showName) party.name else null)
                line(R.id.hours, if (room >= hoursH) hours else null)
            } else if (developing > 0) {
                line(R.id.partyName, null)
                line(R.id.hours, null)
                count(developing)
                line(R.id.label, if (developing == 1) "photo developing" else "photos developing")
                countdown("Next ready in ")
                line(R.id.idle, null)
            } else if (opt.idle == "board" && data.board > 0) {
                line(R.id.partyName, null)
                line(R.id.hours, null)
                count(data.board)
                line(R.id.label, if (data.board == 1) "print on the board" else "prints on the board")
                countdown(null)
                line(R.id.idle, null)
            } else {
                line(R.id.partyName, null)
                line(R.id.hours, null)
                count(null)
                line(R.id.label, null)
                countdown(null)
                line(R.id.idle, "Nothing taken yet. Start shooting now!")
            }
            // Developing: the Corkboard. A Party Roll: its info. The latest
            // print: that print or photo. Nothing at all: just the app.
            val tap = when {
                showParty && party != null -> "partyinfo/" + party.id
                developing > 0 -> "corkboard"
                printBitmap != null && print != null -> (if (print.digital) "photo/" else "print/") + print.id
                else -> ""
            }
            // Small: the whole widget is that. Wide and big: only the photo
            // (or the count / party it shows instead) goes there; the stats
            // and the rest just open the app.
            if (wide) {
                views.setOnClickPendingIntent(R.id.root, link(context, "", 1))
                views.setOnClickPendingIntent(R.id.printBox, link(context, tap, 4))
                views.setOnClickPendingIntent(R.id.countBox, link(context, tap, 5))
            } else {
                views.setOnClickPendingIntent(R.id.root, link(context, tap, 1))
            }
            // the DARKROOM mark: just the app, as its icon opens it
            views.setOnClickPendingIntent(R.id.header, link(context, "", 3))

            if (wide) {
                val cams = when {
                    party != null && party.cameras.isNotEmpty() -> party.cameras
                    opt.cameras == "recent" -> data.recent.ifEmpty { data.cameras }
                    opt.cameras == "none" -> emptyList()
                    else -> data.cameras
                }
                val hide = opt.cameras == "none" && party == null
                val shownCams = cams.take(3)
                views.setViewVisibility(R.id.tiles, if (shownCams.isEmpty()) View.GONE else View.VISIBLE)
                views.setViewVisibility(R.id.empty, if (shownCams.isEmpty() && !hide) View.VISIBLE else View.GONE)
                views.setOnClickPendingIntent(R.id.empty, link(context, "", 2))
                if (shownCams.isNotEmpty()) {
                    // the band's size: the widget less its padding (and the left column, wide)
                    val bandW = if (large) (wDp - 28) else (wDp.coerceAtLeast(250) - 28 - 120 - 12)
                    val bandH = if (large) 132 else (hDp.coerceAtLeast(110) - 28)
                    val dir = File(context.filesDir, "widget")
                    val arts = shownCams.map { c -> File(dir, "${c.first}.png").let { if (it.exists()) BitmapFactory.decodeFile(it.path) else null } }
                    views.setImageViewBitmap(R.id.band, band(context, arts, shownCams.map { it.second }, bandW.coerceAtLeast(60), bandH.coerceAtLeast(60)))
                    // a tap over each slice (equal areas: each a third, half, or all of it)
                    for ((i, tap) in listOf(R.id.tap1, R.id.tap2, R.id.tap3).withIndex()) {
                        val cam = shownCams.getOrNull(i)
                        views.setViewVisibility(tap, if (cam == null) View.GONE else View.VISIBLE)
                        if (cam != null) {
                            views.setOnClickPendingIntent(tap, link(context, "camera/${cam.first}", 10 + i))
                            views.setContentDescription(tap, cam.second)
                        }
                    }
                }
            }
            // Tall and narrow: the cameras underneath as stacked chevron rows.
            val tall = !wide && hDp >= 330
            views.setViewVisibility(R.id.column, View.GONE)
            if (tall) {
                val cams = when {
                    party != null && party.cameras.isNotEmpty() -> party.cameras
                    opt.cameras == "recent" -> data.recent.ifEmpty { data.cameras }
                    opt.cameras == "none" -> emptyList()
                    else -> data.cameras
                }.take(3)
                if (cams.isNotEmpty()) {
                    // (what's left under the header and the count / party: at
                    // least 120 dp, about 56 a row)
                    val colW = (wDp - 32).coerceAtLeast(60)
                    val colH = (hDp - 32 - 28 - 10 - 190).coerceIn(120, cams.size * 64)
                    if (Build.VERSION.SDK_INT >= 31) {
                        views.setViewLayoutHeight(R.id.column, colH.toFloat(), android.util.TypedValue.COMPLEX_UNIT_DIP)
                    }
                    val dir = File(context.filesDir, "widget")
                    val arts = cams.map { c -> File(dir, "${c.first}.png").let { if (it.exists()) BitmapFactory.decodeFile(it.path) else null } }
                    views.setImageViewBitmap(R.id.columnBand, column(context, arts, cams.map { it.second }, colW, if (Build.VERSION.SDK_INT >= 31) colH else 150))
                    views.setViewVisibility(R.id.column, View.VISIBLE)
                    for ((i, row) in listOf(R.id.row1, R.id.row2, R.id.row3).withIndex()) {
                        val cam = cams.getOrNull(i)
                        views.setViewVisibility(row, if (cam == null) View.GONE else View.VISIBLE)
                        if (cam != null) {
                            views.setOnClickPendingIntent(row, link(context, "camera/${cam.first}", 20 + i))
                            views.setContentDescription(row, cam.second)
                        }
                    }
                }
            }
            if (large) {
                // the stats the app picked (only ones that mean something now)
                val stats = data.stats.take(4)
                val ids = listOf(
                    Triple(R.id.stat1, R.id.statValue1, R.id.statLabel1),
                    Triple(R.id.stat2, R.id.statValue2, R.id.statLabel2),
                    Triple(R.id.stat3, R.id.statValue3, R.id.statLabel3),
                    Triple(R.id.stat4, R.id.statValue4, R.id.statLabel4),
                )
                // All four boxes the same height: when any label wraps onto a
                // second line, every label gets two lines (each row also
                // matches its tallest box, widget_layouts.py).
                val dm = context.resources.displayMetrics
                val cellPx = (((wDp - 28 - 130 - 12 - 6) / 2f) - 18) * dm.density
                val measure = Paint().apply { textSize = 11 * dm.scaledDensity }
                val lines = if (stats.any { measure.measureText(it.second) > cellPx - 2 * dm.density }) 2 else 1
                for ((i, t) in ids.withIndex()) {
                    views.setInt(t.third, "setMinLines", lines)
                    val st = stats.getOrNull(i)
                    views.setViewVisibility(t.first, if (st == null) View.GONE else View.VISIBLE)
                    if (st != null) {
                        views.setTextViewText(t.second, st.first)
                        views.setTextViewText(t.third, st.second)
                    }
                }
                views.setViewVisibility(R.id.statRow2, if (stats.size > 2) View.VISIBLE else View.GONE)
            }
            manager.updateAppWidget(id, views)
        }

        /// The cameras as rows stacked down a tall, narrow widget: the band's
        /// chevron turned on its side (lines leaning apart across it, rounded
        /// slices of the same height), each camera's picture on the left and
        /// its name beside it.
        private fun column(context: Context, arts: List<Bitmap?>, names: List<String>, wDp: Int, hDp: Int): Bitmap {
            val d = context.resources.displayMetrics.density.coerceAtMost(3f)
            val w = wDp * d
            val h = hDp * d
            val out = Bitmap.createBitmap(w.toInt().coerceAtLeast(1), h.toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
            val c = Canvas(out)
            val n = names.size.coerceIn(1, 3)
            val s = minOf(0.09f * h, w * 0.08f)
            val polys = if (n == 1) listOf(listOf(0f to 0f, w to 0f, w to h, 0f to h)) else {
                // (a line: its left end's height, its right end's)
                val lines = (1 until n).map { i -> val y = i * h / n; val lean = if (n == 3 && i == 2) -s else s; (y - lean) to (y + lean) }
                var prev = 0f to 0f
                (0 until n).map { i ->
                    val next = if (i < n - 1) lines[i] else (h to h)
                    val p = listOf(0f to prev.first, w to prev.second, w to next.second, 0f to next.first)
                    prev = next
                    p
                }
            }
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            val font = try {
                if (Build.VERSION.SDK_INT >= 26) context.resources.getFont(R.font.barlow_semicondensed_medium) else null
            } catch (e: Exception) { null } ?: android.graphics.Typeface.DEFAULT
            for ((i, raw) in polys.withIndex()) {
                val q = inset(raw, 3 * d)
                val path = roundedPath(q, 11 * d)
                paint.color = Color.WHITE
                paint.shader = android.graphics.LinearGradient(0f, q[0].second, 0f, q[3].second, Color.rgb(44, 44, 53), Color.rgb(27, 27, 33), android.graphics.Shader.TileMode.CLAMP)
                paint.style = Paint.Style.FILL
                c.drawPath(path, paint)
                paint.shader = null
                paint.style = Paint.Style.STROKE
                paint.strokeWidth = 1f * d
                paint.color = Color.argb(18, 255, 255, 255)
                c.drawPath(path, paint)
                paint.style = Paint.Style.FILL
                // the slice's middle and its narrowest height
                val top = maxOf(q[0].second, q[1].second)
                val bottom = minOf(q[2].second, q[3].second)
                val cy = (q.sumOf { it.second.toDouble() } / 4).toFloat()
                val art = minOf((bottom - top) - 8 * d, 40 * d, w * 0.3f).coerceAtLeast(16 * d)
                val left = 10 * d
                arts.getOrNull(i)?.let { b ->
                    val sc = minOf(art / b.width, art / b.height)
                    val bw = b.width * sc
                    val bh = b.height * sc
                    val pic = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
                    pic.setShadowLayer(2 * d, 0f, 2 * d, Color.argb(140, 0, 0, 0))
                    c.drawBitmap(b, null, RectF(left + (art - bw) / 2, cy - bh / 2, left + (art + bw) / 2, cy + bh / 2), pic)
                    b.recycle()
                }
                // the name: whole words, up to two lines, smaller until it fits
                val textW = (w - left - art - 8 * d - 8 * d).coerceAtLeast(24 * d)
                val text = android.text.TextPaint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(243, 238, 230); typeface = font }
                val words = names[i].split(' ').filter { it.isNotEmpty() }
                var size = 13f * d
                var layout: android.text.StaticLayout
                while (true) {
                    text.textSize = size
                    layout = android.text.StaticLayout.Builder.obtain(names[i], 0, names[i].length, text, textW.toInt())
                        .setBreakStrategy(android.text.Layout.BREAK_STRATEGY_SIMPLE)
                        .setMaxLines(2)
                        .setEllipsize(android.text.TextUtils.TruncateAt.END)
                        .build()
                    val fits = words.all { text.measureText(it) <= textW } && layout.getEllipsisCount(layout.lineCount - 1) == 0 &&
                        layout.height <= (bottom - top) - 4 * d
                    if (fits || size <= 9f * d) break
                    size -= 0.5f * d
                }
                c.save()
                c.translate(left + art + 8 * d, cy - layout.height / 2f)
                layout.draw(c)
                c.restore()
            }
            return out
        }

        /// The camera band as one picture: chevron slices of the same area
        /// (lines leaning apart; one line for two; the whole band for one),
        /// rounded, each camera centred in its slice's wide half and sized
        /// to it, its name wrapping and shrinking to fit.
        private fun band(context: Context, arts: List<Bitmap?>, names: List<String>, wDp: Int, hDp: Int): Bitmap {
            val d = context.resources.displayMetrics.density.coerceAtMost(3f)
            val w = wDp * d
            val h = hDp * d
            val out = Bitmap.createBitmap(w.toInt().coerceAtLeast(1), h.toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
            val c = Canvas(out)
            val n = names.size.coerceIn(1, 3)
            val s = minOf(0.09f * w, h * 0.35f)
            val polys = if (n == 1) listOf(listOf(0f to 0f, w to 0f, w to h, 0f to h)) else {
                val lines = (1 until n).map { i -> val x = i * w / n; val lean = if (n == 3 && i == 2) -s else s; (x - lean) to (x + lean) }
                var prev = 0f to 0f
                (0 until n).map { i ->
                    val next = if (i < n - 1) lines[i] else (w to w)
                    val p = listOf(prev.first to 0f, next.first to 0f, next.second to h, prev.second to h)
                    prev = next
                    p
                }
            }
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            val font = try {
                if (Build.VERSION.SDK_INT >= 26) context.resources.getFont(R.font.barlow_semicondensed_medium) else null
            } catch (e: Exception) { null } ?: android.graphics.Typeface.DEFAULT
            for ((i, raw) in polys.withIndex()) {
                val q = inset(raw, 3 * d)
                val path = roundedPath(q, 11 * d)
                // (opaque: the outline's faint colour left on the paint made
                // every slice after the first nearly see-through)
                paint.color = Color.WHITE
                paint.shader = android.graphics.LinearGradient(0f, 0f, 0f, h, Color.rgb(44, 44, 53), Color.rgb(27, 27, 33), android.graphics.Shader.TileMode.CLAMP)
                paint.style = Paint.Style.FILL
                c.drawPath(path, paint)
                paint.shader = null
                paint.style = Paint.Style.STROKE
                paint.strokeWidth = 1f * d
                paint.color = Color.argb(18, 255, 255, 255)
                c.drawPath(path, paint)
                paint.style = Paint.Style.FILL
                // the slice's width at a height
                fun span(y: Float): Pair<Float, Float> {
                    val t = y / h
                    return (q[0].first + (q[3].first - q[0].first) * t) to (q[1].first + (q[2].first - q[1].first) * t)
                }
                fun across(y: Float) = span(y).let { it.second - it.first }
                // Every camera centred the same way: the picture and name as
                // one block in the middle of the slice, at the same height in
                // each, sized by the band's height (not squeezed by a narrow
                // slice) and kept off its slanted edges.
                val pad = 8 * d
                val gap = 4 * d
                val textW = (across(h / 2) - 10 * d).coerceAtLeast(26 * d)
                // the name: whole words, up to two lines, smaller until it fits
                val text = android.text.TextPaint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(243, 238, 230); typeface = font }
                val words = names[i].split(' ').filter { it.isNotEmpty() }
                var size = 13f * d
                var layout: android.text.StaticLayout
                while (true) {
                    text.textSize = size
                    layout = android.text.StaticLayout.Builder.obtain(names[i], 0, names[i].length, text, textW.toInt())
                        .setAlignment(android.text.Layout.Alignment.ALIGN_CENTER)
                        .setBreakStrategy(android.text.Layout.BREAK_STRATEGY_SIMPLE)
                        .setMaxLines(2)
                        .setEllipsize(android.text.TextUtils.TruncateAt.END)
                        .build()
                    val wordsFit = words.all { text.measureText(it) <= textW }
                    if ((wordsFit && layout.lineCount <= 2 && layout.getEllipsisCount(layout.lineCount - 1) == 0) || size <= 9f * d) break
                    size -= 0.5f * d
                }
                val textH = layout.height.toFloat()
                var art = minOf(h * 0.42f, 76 * d, h - 2 * pad - gap - textH).coerceAtLeast(16 * d)
                // (the picture's top row stays inside the slanted sides)
                val block = art + gap + textH
                val top0 = (h - block) / 2
                val narrow = minOf(across(top0), across(top0 + art)) - 8 * d
                art = minOf(art, narrow).coerceAtLeast(16 * d)
                val top = (h - (art + gap + textH)) / 2
                val mid = span(h / 2)
                val cx = (mid.first + mid.second) / 2
                arts.getOrNull(i)?.let { b ->
                    val sc = minOf(art / b.width, art / b.height)
                    val bw = b.width * sc
                    val bh = b.height * sc
                    val pic = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
                    pic.setShadowLayer(2 * d, 0f, 2 * d, Color.argb(140, 0, 0, 0))
                    c.drawBitmap(b, null, RectF(cx - bw / 2, top + (art - bh) / 2, cx + bw / 2, top + (art + bh) / 2), pic)
                    b.recycle()
                }
                c.save()
                c.translate(cx - textW / 2, top + art + gap)
                layout.draw(c)
                c.restore()
            }
            return out
        }

        /// [p] with every edge moved in by [g].
        private fun inset(p: List<Pair<Float, Float>>, g: Float): List<Pair<Float, Float>> {
            val n = p.size
            val cx = p.sumOf { it.first.toDouble() }.toFloat() / n
            val cy = p.sumOf { it.second.toDouble() }.toFloat() / n
            val lines = (0 until n).map { i ->
                val a = p[i]
                val b = p[(i + 1) % n]
                var nx = b.second - a.second
                var ny = a.first - b.first
                val l = kotlin.math.hypot(nx, ny).coerceAtLeast(0.001f)
                nx /= l; ny /= l
                val mx = (a.first + b.first) / 2
                val my = (a.second + b.second) / 2
                if ((cx - mx) * nx + (cy - my) * ny < 0) { nx = -nx; ny = -ny }
                (a.first + nx * g to a.second + ny * g) to (b.first + nx * g to b.second + ny * g)
            }
            return (0 until n).map { i -> cross(lines[(i - 1 + n) % n], lines[i]) }
        }

        private fun cross(l1: Pair<Pair<Float, Float>, Pair<Float, Float>>, l2: Pair<Pair<Float, Float>, Pair<Float, Float>>): Pair<Float, Float> {
            val (p1, p2) = l1
            val (p3, p4) = l2
            val den = (p1.first - p2.first) * (p3.second - p4.second) - (p1.second - p2.second) * (p3.first - p4.first)
            if (kotlin.math.abs(den) < 0.0001f) return p2
            val t = ((p1.first - p3.first) * (p3.second - p4.second) - (p1.second - p3.second) * (p3.first - p4.first)) / den
            return (p1.first + t * (p2.first - p1.first)) to (p1.second + t * (p2.second - p1.second))
        }

        private fun roundedPath(p: List<Pair<Float, Float>>, r: Float): android.graphics.Path {
            val path = android.graphics.Path()
            val n = p.size
            for (i in 0 until n) {
                val p0 = p[(i - 1 + n) % n]
                val p1 = p[i]
                val p2 = p[(i + 1) % n]
                val v1x = p0.first - p1.first; val v1y = p0.second - p1.second
                val v2x = p2.first - p1.first; val v2y = p2.second - p1.second
                val l1 = kotlin.math.hypot(v1x, v1y)
                val l2 = kotlin.math.hypot(v2x, v2y)
                val rr = minOf(r, l1 / 2.2f, l2 / 2.2f)
                val ax = p1.first + v1x / l1 * rr; val ay = p1.second + v1y / l1 * rr
                val bx = p1.first + v2x / l2 * rr; val by = p1.second + v2y / l2 * rr
                if (i == 0) path.moveTo(ax, ay) else path.lineTo(ax, ay)
                path.quadTo(p1.first, p1.second, bx, by)
            }
            path.close()
            return path
        }

        /// "Developed 2 hours ago" / "Took 3 days ago".
        private fun caption(p: Print, now: Long): String {
            val minutes = ((now - p.at) / 60000).toInt()
            val ago = when {
                minutes < 1 -> "just now"
                minutes < 60 -> "${minutes}m ago"
                minutes < 24 * 60 -> "${minutes / 60}h ago"
                else -> "${minutes / (24 * 60)}d ago"
            }
            return (if (p.digital) "Took " else "Developed ") + ago
        }

        /// The photo as a little print: a white border, a soft shadow, and its
        /// own slight tilt (widgets can't turn a picture themselves).
        private fun printBitmap(context: Context, p: Print, behind: List<Print>): Bitmap? {
            val dir = File(context.filesDir, "widget")
            fun load(x: Print) = File(dir, "${x.file}.png").let { if (it.exists()) BitmapFactory.decodeFile(it.path) else null }
            val photo = load(p) ?: return null
            val d = context.resources.displayMetrics.density
            val maxW = 120 * d
            val maxH = 92 * d
            val border = 4 * d
            fun size(b: Bitmap): Pair<Float, Float> {
                val s = minOf((maxW - 2 * border) / b.width, (maxH - 2 * border) / b.height)
                return (b.width * s + 2 * border) to (b.height * s + 2 * border)
            }
            // The cards behind, as they'll lie: tilt, nudge, size.
            data class Spot(val b: Bitmap, val angle: Float, val dx: Float, val dy: Float, val k: Float)
            val spots = mutableListOf<Spot>()
            for ((i, x) in behind.withIndex().reversed()) {
                val b = load(x) ?: continue
                spots += Spot(b, (if (i == 0) -6f else 6f) + x.tilt * 0.4f, (if (i == 0) -5f else 5f) * d, (if (i == 0) -2f else 2f) * d, 0.9f - i * 0.05f)
            }
            spots += Spot(photo, p.tilt, 0f, 0f, 1f)
            // The picture is as big as all of them together, turned as they
            // are (sized to the front print alone, a wider one behind it was
            // cut off at the sides), plus room for the shadow.
            var halfW = 0f
            var halfH = 0f
            for (sp in spots) {
                val (cw, ch) = size(sp.b)
                val rad = Math.toRadians(sp.angle.toDouble())
                val cos = kotlin.math.abs(Math.cos(rad)).toFloat()
                val sin = kotlin.math.abs(Math.sin(rad)).toFloat()
                halfW = maxOf(halfW, (cw * cos + ch * sin) * sp.k / 2 + kotlin.math.abs(sp.dx))
                halfH = maxOf(halfH, (cw * sin + ch * cos) * sp.k / 2 + kotlin.math.abs(sp.dy))
            }
            val pad = 6 * d
            val out = Bitmap.createBitmap((2 * (halfW + pad)).toInt(), (2 * (halfH + pad)).toInt(), Bitmap.Config.ARGB_8888)
            val c = Canvas(out)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            fun card(b: Bitmap, angle: Float, dx: Float, dy: Float, k: Float) {
                c.save()
                c.translate(out.width / 2f + dx, out.height / 2f + dy)
                c.rotate(angle)
                c.scale(k, k)
                // (each in its own shape, fitted to the same box)
                val (cw, ch) = size(b)
                val r = RectF(-cw / 2, -ch / 2, cw / 2, ch / 2)
                paint.color = Color.rgb(244, 239, 230)
                paint.setShadowLayer(3 * d, 0f, 2 * d, Color.argb(128, 0, 0, 0))
                c.drawRoundRect(r, 3 * d, 3 * d, paint)
                paint.clearShadowLayer()
                c.drawBitmap(b, null, RectF(r.left + border, r.top + border, r.right - border, r.bottom - border), paint)
                c.restore()
                b.recycle()
            }
            for (sp in spots) card(sp.b, sp.angle, sp.dx, sp.dy, sp.k)
            return out
        }

        /// Redraw when the next print is ready (the count goes down then), or
        /// in half an hour (the latest print's "2 hours ago").
        private fun schedule(context: Context) {
            val now = System.currentTimeMillis()
            val data = load(context)
            // (and when a Party Roll opens or ends: its numbers show, then go)
            val times = data.ready + (data.party?.ready ?: emptyList()) + listOfNotNull(data.party?.starts, data.party?.ends)
            val next = times.filter { it > now }.minOrNull() ?: (now + 30 * 60 * 1000L)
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

    override fun onDeleted(context: Context, ids: IntArray) {
        val e = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
        for (id in ids) for (k in listOf("party", "cameras", "idle")) e.remove("w$id.$k")
        e.apply()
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
        when (intent.action) {
            REFRESH -> updateAll(context)
            LIVE_TICK -> tickLive(context)
        }
    }
}
