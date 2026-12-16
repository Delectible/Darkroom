package com.dingo.darkroom

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.RectF
import android.graphics.Paint
import android.graphics.Canvas
import android.graphics.Color
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.random.Random

// The photo widget: one of your photos, changing every hour, every day, or
// after a random 1 to 24 hours. From a pool the app shares
// (lib/core/device/widgets.dart "pool", pictures as filesDir/widget_pool),
// with each widget's choices (PhotoWidgetSettings) in prefs. The system's
// hourly update checks whether it's time for a new one.
class PhotoWidget : AppWidgetProvider() {
    companion object {
        private const val PREFS = "darkroom_photo_widget"

        fun savePool(context: Context, json: String, images: Map<String, ByteArray>) {
            val dir = File(context.filesDir, "widget_pool").apply { mkdirs() }
            for ((key, bytes) in images) if (key.startsWith("pool_")) File(dir, key.removePrefix("pool_") + ".jpg").writeBytes(bytes)
            try {
                val ids = pool(json).map { it.id }.toSet()
                dir.listFiles()?.forEach { if (it.nameWithoutExtension !in ids) it.delete() }
            } catch (e: Exception) {
            }
        }

        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            for (id in manager.getAppWidgetIds(ComponentName(context, PhotoWidget::class.java))) draw(context, manager, id)
        }

        /** [stamped]: the photo carries its own date stamp (bottom right). */
        class Photo(val id: String, val at: Long, val digital: Boolean, val cats: List<String>, val camera: String, val stamped: Boolean = false)

        fun pool(json: String?): List<Photo> {
            if (json == null) return emptyList()
            val a = JSONObject(json).optJSONArray("pool") ?: return emptyList()
            return (0 until a.length()).map { a.getJSONObject(it) }.map { p ->
                val cats = p.optJSONArray("cats")?.let { c -> (0 until c.length()).map { c.getString(it) } } ?: emptyList()
                Photo(p.optString("id"), p.optLong("at"), p.optBoolean("digital"), cats, p.optString("camera"), p.optBoolean("stamped"))
            }
        }

        fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

        private fun link(context: Context, route: String, code: Int): PendingIntent {
            val intent = (context.packageManager.getLaunchIntentForPackage(context.packageName) ?: Intent())
                .setAction(Intent.ACTION_VIEW)
                .setData(Uri.parse("darkroom://open/$route"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            return PendingIntent.getActivity(context, code, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }

        /// What to say when there's nothing to show.
        fun emptyText(source: String, anything: Boolean): String = if (!anything) "Nothing taken yet.\nStart shooting now!" else when (source) {
            "film" -> "No film prints yet.\nLoad a roll and shoot!"
            "digital" -> "No digital photos yet.\nGrab a digital camera!"
            "favourites" -> "No favourites yet.\nTap the star on a print you love."
            "party" -> "No Party Roll photos yet.\nSave some from a party."
            else -> "Nothing taken yet.\nStart shooting now!"
        }

        private fun poolHere(context: Context): List<Photo> {
            val json = context.getSharedPreferences("darkroom_widget", Context.MODE_PRIVATE).getString("json", null)
            val dir = File(context.filesDir, "widget_pool")
            return (try { pool(json) } catch (e: Exception) { emptyList() }).filter { File(dir, "${it.id}.jpg").exists() }
        }

        /// The photo widget [id] shows now, then up to three more (a collage),
        /// the same ones each redraw until the photo changes.
        private fun shown(context: Context, id: Int, list: List<Photo>): List<Photo> {
            if (list.isEmpty()) return emptyList()
            val first = list.firstOrNull { it.id == prefs(context).getString("$id.pick", null) } ?: list.maxByOrNull { it.at }!!
            val rest = list.filter { it.id != first.id }.shuffled(Random(first.id.hashCode()))
            return listOf(first) + rest.take(3)
        }

        /// The settings' preview: the widget as it will look, [sizeDp] square.
        fun preview(context: Context, id: Int, style: String, showDate: Boolean, collage: Boolean, source: String, sizeDp: Int): Bitmap {
            val all = poolHere(context)
            val list = all.filter { source == "everything" || source in it.cats }
            return render(context, sizeDp, sizeDp, shown(context, id, list), style, showDate, collage,
                if (list.isEmpty()) emptyText(source, all.isNotEmpty()) else null)
        }

        /// The picture's size in px for a [wDp] x [hDp] widget: square, up
        /// to 1.4 wide; a tall widget gets a square in its middle.
        private fun shape(context: Context, wDp: Int, hDp: Int): Pair<Float, Float> {
            val d = context.resources.displayMetrics.density
            val ratio = (wDp.toFloat() / hDp.coerceAtLeast(1)).coerceIn(1f, 1.4f)
            var w = wDp * d
            var h = w / ratio
            if (h > hDp * d) { h = hDp * d; w = h * ratio }
            return w to h
        }

        /// How many photos the picture shows: four in a grid, three across,
        /// or one.
        private fun tiles(context: Context, wDp: Int, hDp: Int, photos: Int, collage: Boolean): Int {
            val d = context.resources.displayMetrics.density
            val (w, h) = shape(context, wDp, hDp)
            return when {
                !collage -> 1
                minOf(w, h) >= 200 * d && photos >= 4 -> 4
                w >= 250 * d && photos >= 3 -> 3
                else -> 1
            }
        }

        /// The whole widget as one picture, [wDp] x [hDp] at most, kept square
        /// or a little wider (never stretched to the widget's own shape):
        /// one photo in [style], or (when [collage] and there's room) three
        /// across or four in a grid; [empty]: the message instead.
        fun render(context: Context, wDp: Int, hDp: Int, photos: List<Photo>, style: String, showDate: Boolean, collage: Boolean, empty: String?): Bitmap {
            val d = context.resources.displayMetrics.density
            val (w, h) = shape(context, wDp, hDp)
            // (kept under the size a widget picture may be)
            val cap = 720f / maxOf(w, h)
            val k = if (cap < 1f) cap else 1f
            val bw = (w * k).toInt().coerceAtLeast(1)
            val bh = (h * k).toInt().coerceAtLeast(1)
            val u = d * k // one dp in the picture
            val out = Bitmap.createBitmap(bw, bh, Bitmap.Config.ARGB_8888)
            val c = Canvas(out)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            val full = RectF(0f, 0f, bw.toFloat(), bh.toFloat())
            val clip = android.graphics.Path().apply { addRoundRect(full, 22 * u, 22 * u, android.graphics.Path.Direction.CW) }
            c.clipPath(clip)
            val dir = File(context.filesDir, "widget_pool")

            if (empty != null || photos.isEmpty()) {
                c.drawColor(Color.rgb(14, 14, 18))
                val text = android.text.TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.rgb(243, 238, 230)
                    textSize = (bw / 13f).coerceIn(11 * u, 15 * u)
                    typeface = try {
                        if (android.os.Build.VERSION.SDK_INT >= 26) context.resources.getFont(R.font.barlow_semicondensed_medium) else null
                    } catch (e: Exception) { null } ?: android.graphics.Typeface.DEFAULT
                }
                val msg = empty ?: emptyText("everything", false)
                val layout = android.text.StaticLayout.Builder.obtain(msg, 0, msg.length, text, (bw - 28 * u).toInt().coerceAtLeast(1))
                    .setAlignment(android.text.Layout.Alignment.ALIGN_CENTER).build()
                // a little stack of empty frames above the words
                val fw = bw * 0.22f
                val fx = bw / 2f
                val fy = (bh - layout.height) / 2f - fw * 0.55f
                paint.style = Paint.Style.STROKE
                paint.strokeWidth = 1.6f * u
                for ((n, a) in listOf(-8f, 6f).withIndex()) {
                    c.save()
                    c.rotate(a, fx, fy)
                    paint.color = if (n == 0) Color.rgb(90, 88, 84) else Color.rgb(156, 151, 143)
                    c.drawRoundRect(RectF(fx - fw / 2, fy - fw * 0.38f, fx + fw / 2, fy + fw * 0.38f), 3 * u, 3 * u, paint)
                    c.restore()
                }
                paint.style = Paint.Style.FILL
                c.save()
                c.translate(14 * u, fy + fw * 0.6f)
                layout.draw(c)
                c.restore()
                return out
            }

            fun bitmapOf(ph: Photo) = BitmapFactory.decodeFile(File(dir, "${ph.id}.jpg").path)
            // A photo with its own date stamp is cropped from its bottom right
            // corner, where every stamp sits, so the stamp stays in view (and
            // the widget adds none of its own).
            fun cover(b: Bitmap?, dst: RectF, corner: Boolean = false) {
                if (b == null) {
                    paint.shader = android.graphics.LinearGradient(
                        0f, dst.top, 0f, dst.bottom,
                        intArrayOf(Color.rgb(246, 207, 138), Color.rgb(228, 138, 78), Color.rgb(109, 59, 76), Color.rgb(30, 26, 42)),
                        null, android.graphics.Shader.TileMode.CLAMP,
                    )
                    c.drawRect(dst, paint)
                    paint.shader = null
                    return
                }
                val sc = maxOf(dst.width() / b.width, dst.height() / b.height)
                val sw = dst.width() / sc
                val sh = dst.height() / sc
                val sx = if (corner) b.width - sw else (b.width - sw) / 2
                val sy = if (corner) b.height - sh else (b.height - sh) / 2
                c.drawBitmap(b, android.graphics.Rect(sx.toInt(), sy.toInt(), (sx + sw).toInt(), (sy + sh).toInt()), dst, paint)
                b.recycle()
            }
            fun stamp(at: Long, right: Float, bottom: Float, size: Float) {
                paint.typeface = android.graphics.Typeface.MONOSPACE
                paint.textSize = size
                paint.color = Color.rgb(255, 154, 46)
                paint.setShadowLayer(size * 0.35f, 0f, 0f, Color.argb(179, 255, 122, 0))
                val t = SimpleDateFormat("''yy MM dd", Locale.US).format(Date(at))
                c.drawText(t, right - paint.measureText(t), bottom, paint)
                paint.clearShadowLayer()
            }

            // a collage, when it's on and there's room
            val tiles = tiles(context, wDp, hDp, photos.size, collage)
            if (tiles > 1) {
                val print = style == "print"
                c.drawColor(if (print) Color.rgb(243, 238, 230) else Color.rgb(14, 14, 18))
                val pad = (if (print) 10 else 3) * u
                val gap = (if (print) 8 else 3) * u
                val cells = if (tiles == 4) {
                    val cw = (bw - 2 * pad - gap) / 2
                    val ch = (bh - 2 * pad - gap) / 2
                    (0 until 4).map { RectF(pad + (it % 2) * (cw + gap), pad + (it / 2) * (ch + gap), pad + (it % 2) * (cw + gap) + cw, pad + (it / 2) * (ch + gap) + ch) }
                } else {
                    val cw = (bw - 2 * pad - 2 * gap) / 3
                    (0 until 3).map { RectF(pad + it * (cw + gap), pad, pad + it * (cw + gap) + cw, bh - pad) }
                }
                for ((n, r) in cells.withIndex()) {
                    val ph = photos[n]
                    c.save()
                    val rr = android.graphics.Path().apply { addRoundRect(r, (if (print) 3 else 10) * u, (if (print) 3 else 10) * u, android.graphics.Path.Direction.CW) }
                    c.clipPath(rr)
                    cover(bitmapOf(ph), r, ph.stamped)
                    c.restore()
                    if (showDate && style == "stamp" && !ph.stamped) stamp(ph.at, r.right - 6 * u, r.bottom - 6 * u, 10 * u)
                }
                return out
            }

            val ph = photos.first()
            val date = Date(ph.at)
            when (style) {
                "print" -> {
                    c.drawColor(Color.rgb(243, 238, 230))
                    val inner = RectF(9 * u, 9 * u, bw - 9 * u, bh - 32 * u)
                    c.save()
                    c.clipRect(inner)
                    cover(bitmapOf(ph), inner, ph.stamped)
                    c.restore()
                    if (showDate) {
                        paint.color = Color.rgb(74, 63, 53)
                        paint.textSize = 14 * u
                        paint.typeface = android.graphics.Typeface.create(android.graphics.Typeface.SERIF, android.graphics.Typeface.ITALIC)
                        c.drawText(SimpleDateFormat("MMM d ''yy", Locale.getDefault()).format(date), 12 * u, bh - 12 * u, paint)
                    }
                }
                "clean" -> {
                    cover(bitmapOf(ph), full, ph.stamped)
                    if (showDate) {
                        paint.shader = android.graphics.LinearGradient(0f, bh - 64 * u, 0f, bh.toFloat(), Color.TRANSPARENT, Color.argb(166, 0, 0, 0), android.graphics.Shader.TileMode.CLAMP)
                        c.drawRect(0f, bh - 64 * u, bw.toFloat(), bh.toFloat(), paint)
                        paint.shader = null
                        paint.color = Color.WHITE
                        paint.typeface = android.graphics.Typeface.DEFAULT_BOLD
                        paint.textSize = 13 * u
                        val hasCam = ph.camera.isNotEmpty()
                        c.drawText(SimpleDateFormat("EEEE, MMM d", Locale.getDefault()).format(date), 13 * u, bh - (if (hasCam) 26 else 12) * u, paint)
                        if (hasCam) {
                            paint.typeface = android.graphics.Typeface.DEFAULT
                            paint.textSize = 11 * u
                            paint.alpha = 204
                            c.drawText(ph.camera, 13 * u, bh - 11 * u, paint)
                            paint.alpha = 255
                        }
                    }
                }
                else -> {
                    cover(bitmapOf(ph), full, ph.stamped)
                    if (showDate && !ph.stamped) stamp(ph.at, bw - 12 * u, bh - 10 * u, 17 * u)
                }
            }
            return out
        }

        fun draw(context: Context, manager: AppWidgetManager, id: Int) {
            val p = prefs(context)
            val every = p.getString("$id.every", "day")!!
            val source = p.getString("$id.source", "everything")!!
            val style = p.getString("$id.style", "stamp")!!
            val showDate = p.getBoolean("$id.date", true)
            val collage = p.getBoolean("$id.collage", true)
            val all = poolHere(context)
            val list = all.filter { source == "everything" || source in it.cats }
            // time for a new one?
            val now = System.currentTimeMillis()
            if (list.isNotEmpty()) {
                val pick = list.firstOrNull { it.id == p.getString("$id.pick", null) }
                val next = p.getLong("$id.next", 0)
                if (pick == null || now >= next || p.getString("$id.for", "") != "$every/$source") {
                    val others = list.filter { it.id != pick?.id }.ifEmpty { list }
                    val chosen = others[Random.nextInt(others.size)]
                    val cal = java.util.Calendar.getInstance()
                    val nextAt = when (every) {
                        "hour" -> {
                            cal.set(java.util.Calendar.MINUTE, 0); cal.set(java.util.Calendar.SECOND, 0)
                            cal.timeInMillis + 3600_000
                        }
                        "random" -> now + Random.nextLong(3600_000, 24 * 3600_000L + 1)
                        else -> {
                            cal.set(java.util.Calendar.HOUR_OF_DAY, 0); cal.set(java.util.Calendar.MINUTE, 0)
                            cal.set(java.util.Calendar.SECOND, 0); cal.add(java.util.Calendar.DAY_OF_MONTH, 1)
                            cal.timeInMillis
                        }
                    }
                    p.edit().putString("$id.pick", chosen.id).putLong("$id.next", nextAt).putString("$id.for", "$every/$source").apply()
                }
            }
            val photos = shown(context, id, list)
            val size = manager.getAppWidgetOptions(id)
            val wDp = (size?.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH) ?: 170).coerceAtLeast(60)
            val hDp = (size?.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT) ?: 170).coerceAtLeast(60)
            val picture = render(context, wDp, hDp, photos, style, showDate, collage,
                if (list.isEmpty()) emptyText(source, all.isNotEmpty()) else null)

            // A new photo crossfades in: the flipper's other side gets it and
            // turns (the last picture kept, for the side going out). The same
            // photo again (the widget is redrawn often): both sides get it and
            // the flipper isn't touched, as telling it a side, even the one it
            // shows, replays the fade (the photo blinked on every redraw).
            val views = RemoteViews(context.packageName, R.layout.widget_photo)
            val key = "$style/$showDate/$collage/${wDp}x$hDp/" + (photos.joinToString(",") { it.id }.ifEmpty { "empty:$source" })
            val side = p.getInt("$id.side", 0)
            val changed = p.getString("$id.key", null) != key
            val last = File(context.cacheDir, "photo_widget_$id.png")
            val newSide = if (changed) 1 - side else side
            val sides = listOf(R.id.photo_a, R.id.photo_b)
            if (changed) {
                val old = if (last.exists()) BitmapFactory.decodeFile(last.path) else null
                views.setImageViewBitmap(sides[side], old ?: picture)
                views.setImageViewBitmap(sides[newSide], picture)
                views.setDisplayedChild(R.id.photo_flip, newSide)
            } else {
                for (s in sides) views.setImageViewBitmap(s, picture)
            }
            if (changed || !last.exists()) try {
                last.outputStream().use { picture.compress(Bitmap.CompressFormat.PNG, 100, it) }
            } catch (e: Exception) {}
            p.edit().putInt("$id.side", newSide).putString("$id.key", key).apply()
            val first = photos.firstOrNull()
            val tap = if (first == null || list.isEmpty()) "camera" else if (first.digital) "photo/${first.id}" else "print/${first.id}"
            views.setOnClickPendingIntent(R.id.photo_root, link(context, tap, 4000 + id))
            // A collage: each photo a tap to itself (the picture is one
            // bitmap; clear cells over it, sized to its cells: it sits in the
            // widget's middle, kept to its own shape)
            val n = if (list.isEmpty()) 1 else tiles(context, wDp, hDp, photos.size, collage)
            views.setViewVisibility(R.id.photo_taps, if (n > 1) View.VISIBLE else View.GONE)
            if (n > 1) {
                val d = context.resources.displayMetrics.density
                val (pw, ph) = shape(context, wDp, hDp)
                val across = if (n == 4) 2 else 3
                val down = if (n == 4) 2 else 1
                views.setFloat(R.id.photo_taps, "setWeightSum", down * maxOf(1f, hDp * d / ph))
                for (row in listOf(R.id.photo_row1, R.id.photo_row2)) {
                    views.setFloat(row, "setWeightSum", across * maxOf(1f, wDp * d / pw))
                }
                views.setViewVisibility(R.id.photo_row2, if (down == 2) View.VISIBLE else View.GONE)
                views.setViewVisibility(R.id.photo_tap2, if (across == 3) View.VISIBLE else View.GONE)
                val cells = if (n == 4) listOf(R.id.photo_tap0, R.id.photo_tap1, R.id.photo_tap3, R.id.photo_tap4)
                    else listOf(R.id.photo_tap0, R.id.photo_tap1, R.id.photo_tap2)
                for ((i, cell) in cells.withIndex()) {
                    val ph2 = photos[i]
                    val route = if (ph2.digital) "photo/${ph2.id}" else "print/${ph2.id}"
                    views.setOnClickPendingIntent(cell, link(context, route, 100_000 + id * 8 + i))
                }
            }
            views.setContentDescription(R.id.photo_root, if (first == null) "Darkroom photo" else "Your photo")
            manager.updateAppWidget(id, views)
        }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) draw(context, manager, id)
    }

    // (resized: drawn again at its new shape)
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: android.os.Bundle) {
        draw(context, manager, id)
    }

    override fun onDeleted(context: Context, ids: IntArray) {
        val e = prefs(context).edit()
        for (id in ids) {
            for (k in listOf("every", "source", "style", "date", "collage", "pick", "next", "for", "side", "key")) e.remove("$id.$k")
            File(context.cacheDir, "photo_widget_$id.png").delete()
        }
        e.apply()
    }
}
