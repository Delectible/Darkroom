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

        fun redraw(context: Context, id: Int) = draw(context, AppWidgetManager.getInstance(context), id)

        private fun draw(context: Context, manager: AppWidgetManager, id: Int) {
            val data = load(context)
            val opt = options(context, id)
            val size = manager.getAppWidgetOptions(id)
            val wDp = size?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) ?: 0
            val hDp = size?.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT) ?: 0
            val wide = wDp >= 250
            val views = RemoteViews(context.packageName, if (wide) R.layout.widget_medium else R.layout.widget_small)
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
            // The big number: a roll up to the new one when it changes.
            fun count(n: Int?) {
                views.setViewVisibility(R.id.countFlip, if (n == null) View.GONE else View.VISIBLE)
                if (n == null) return
                val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                val was = prefs.getInt("w$id.count", -1)
                var side = prefs.getInt("w$id.countSide", 0)
                if (was != n) {
                    views.setTextViewText(if (side == 0) R.id.count0 else R.id.count1, if (was < 0) n.toString() else was.toString())
                    side = 1 - side
                    prefs.edit().putInt("w$id.count", n).putInt("w$id.countSide", side).apply()
                }
                views.setTextViewText(if (side == 0) R.id.count0 else R.id.count1, n.toString())
                views.setDisplayedChild(R.id.countFlip, side)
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
                // PARTY PHOTOS, one big number, how many are yours; the party
                // and its hours under it.
                val open = now >= party.starts
                line(R.id.partyLabel, if (open) "PARTY PHOTOS" else null)
                count(if (open) party.shots else null)
                line(R.id.label, if (open && party.mine > 0) "${party.mine} yours" else null)
                countdown(if (inParty && developing > 0) "$developing developing · " else null)
                line(R.id.idle, party.name + "\n" + (if (open) party.live else party.opens))
            } else if (developing > 0) {
                line(R.id.partyLabel, null)
                count(developing)
                line(R.id.label, if (developing == 1) "photo developing" else "photos developing")
                countdown("Next ready in ")
                line(R.id.idle, null)
            } else if (opt.idle == "board" && data.board > 0) {
                line(R.id.partyLabel, null)
                count(data.board)
                line(R.id.label, if (data.board == 1) "print on the board" else "prints on the board")
                countdown(null)
                line(R.id.idle, null)
            } else {
                line(R.id.partyLabel, null)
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
            views.setOnClickPendingIntent(R.id.root, link(context, tap, 1))
            // the DARKROOM mark: just the app, as its icon opens it
            views.setOnClickPendingIntent(R.id.header, link(context, "", 3))

            if (wide) {
                val cams = when {
                    party != null && party.cameras.isNotEmpty() -> party.cameras
                    opt.cameras == "recent" -> data.recent.ifEmpty { data.cameras }
                    opt.cameras == "none" -> emptyList()
                    else -> data.cameras
                }
                val cells = listOf(R.id.cell1, R.id.cell2, R.id.cell3)
                val hide = opt.cameras == "none" && party == null
                views.setViewVisibility(R.id.tiles, if (cams.isEmpty()) View.GONE else View.VISIBLE)
                views.setViewVisibility(R.id.empty, if (cams.isEmpty() && !hide) View.VISIBLE else View.GONE)
                views.setOnClickPendingIntent(R.id.empty, link(context, "", 2))
                // each cell's size: the widget less its padding and the left column
                val n = cams.size.coerceIn(1, 3)
                val cellW = ((wDp.coerceAtLeast(250) - 28 - 120 - 12 - 6 * (n - 1)) / n).coerceAtLeast(40)
                val cellH = (hDp.coerceAtLeast(110) - 28).coerceAtLeast(60)
                val dir = File(context.filesDir, "widget")
                for ((i, cell) in cells.withIndex()) {
                    val cam = cams.getOrNull(i)
                    if (cam == null) {
                        views.setViewVisibility(cell, View.GONE)
                        continue
                    }
                    views.setViewVisibility(cell, View.VISIBLE)
                    val file = File(dir, "${cam.first}.png")
                    val art = if (file.exists()) BitmapFactory.decodeFile(file.path) else null
                    // (three: the middle one dropped, staggered)
                    val drop = n == 3 && i == 1
                    views.setImageViewBitmap(cell, tile(context, art, cam.second, cellW, cellH, n == 3, drop))
                    views.setContentDescription(cell, cam.second)
                    views.setOnClickPendingIntent(cell, link(context, "camera/${cam.first}", 10 + i))
                }
            }
            manager.updateAppWidget(id, views)
        }

        /// A camera tile drawn into its cell: a square that fits the cell
        /// both ways (never stretched tall), the camera's picture and name;
        /// [stagger]: a little smaller, at the top, or at the bottom ([drop]).
        private fun tile(context: Context, art: Bitmap?, name: String, cellWdp: Int, cellHdp: Int, stagger: Boolean, drop: Boolean): Bitmap {
            val d = context.resources.displayMetrics.density.coerceAtMost(3f)
            val w = (cellWdp * d).toInt().coerceAtLeast(1)
            val h = (cellHdp * d).toInt().coerceAtLeast(1)
            val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val c = Canvas(out)
            val side = minOf(w.toFloat(), h * (if (stagger) 0.84f else 1f))
            val left = (w - side) / 2
            val top = if (!stagger) (h - side) / 2 else if (drop) h - side else 0f
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            paint.color = Color.rgb(26, 26, 32)
            val r = 14 * d * (side / (110 * d)).coerceIn(0.6f, 1f)
            c.drawRoundRect(RectF(left, top, left + side, top + side), r, r, paint)
            // the name, up to two lines, at the bottom
            val text = android.text.TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.rgb(243, 238, 230)
                textSize = (side * 0.11f).coerceIn(9 * d, 12 * d)
                typeface = try {
                    if (Build.VERSION.SDK_INT >= 26) context.resources.getFont(R.font.barlow_semicondensed_medium) else null
                } catch (e: Exception) { null } ?: android.graphics.Typeface.DEFAULT
            }
            val pad = side * 0.07f
            val layout = android.text.StaticLayout.Builder
                .obtain(name, 0, name.length, text, (side - 2 * pad).toInt().coerceAtLeast(1))
                .setAlignment(android.text.Layout.Alignment.ALIGN_CENTER)
                .setMaxLines(2)
                .setEllipsize(android.text.TextUtils.TruncateAt.END)
                .build()
            val textTop = top + side - pad - layout.height
            c.save()
            c.translate(left + pad, textTop)
            layout.draw(c)
            c.restore()
            // the picture above it, fitted
            val box = RectF(left + pad, top + pad, left + side - pad, textTop - pad * 0.4f)
            if (art != null && box.height() > 4) {
                val s = minOf(box.width() / art.width, box.height() / art.height)
                val aw = art.width * s
                val ah = art.height * s
                val dst = RectF(box.centerX() - aw / 2, box.centerY() - ah / 2, box.centerX() + aw / 2, box.centerY() + ah / 2)
                c.drawBitmap(art, null, dst, paint)
                art.recycle()
            }
            return out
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
            val scale = minOf((maxW - 2 * border) / photo.width, (maxH - 2 * border) / photo.height)
            val w = photo.width * scale + 2 * border
            val h = photo.height * scale + 2 * border
            val pad = 14 * d
            val out = Bitmap.createBitmap((w + 2 * pad).toInt(), (h + 2 * pad).toInt(), Bitmap.Config.ARGB_8888)
            val c = Canvas(out)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            fun card(b: Bitmap, angle: Float, dx: Float, dy: Float, k: Float) {
                c.save()
                c.translate(out.width / 2f + dx, out.height / 2f + dy)
                c.rotate(angle)
                c.scale(k, k)
                // (each in its own shape, fitted to the same box)
                val s = minOf((maxW - 2 * border) / b.width, (maxH - 2 * border) / b.height)
                val cw = b.width * s + 2 * border
                val ch = b.height * s + 2 * border
                val r = RectF(-cw / 2, -ch / 2, cw / 2, ch / 2)
                paint.color = Color.rgb(244, 239, 230)
                paint.setShadowLayer(3 * d, 0f, 2 * d, Color.argb(128, 0, 0, 0))
                c.drawRoundRect(r, 3 * d, 3 * d, paint)
                paint.clearShadowLayer()
                c.drawBitmap(b, null, RectF(r.left + border, r.top + border, r.right - border, r.bottom - border), paint)
                c.restore()
                b.recycle()
            }
            // the ones before it, stacked and staggered behind
            for ((i, x) in behind.withIndex().reversed()) {
                val b = load(x) ?: continue
                card(b, (if (i == 0) -7f else 8f) + x.tilt * 0.5f, (if (i == 0) -7f else 8f) * d, (if (i == 0) -3f else 2f) * d, 0.9f - i * 0.05f)
            }
            card(photo, p.tilt, 0f, 0f, 1f)
            return out
        }

        /// Redraw when the next print is ready (the count goes down then), or
        /// in half an hour (the latest print's "2 hours ago").
        private fun schedule(context: Context) {
            val now = System.currentTimeMillis()
            val data = load(context)
            // (and when a Party Roll opens or ends: its numbers show, then go)
            val times = data.ready + (data.party?.ready ?: emptyList()) + listOfNotNull(data.party?.starts, data.party?.ends)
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
        if (intent.action == REFRESH) updateAll(context)
    }
}
