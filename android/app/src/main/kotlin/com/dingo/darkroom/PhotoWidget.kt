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

        class Photo(val id: String, val at: Long, val digital: Boolean, val cats: List<String>, val camera: String)

        fun pool(json: String?): List<Photo> {
            if (json == null) return emptyList()
            val a = JSONObject(json).optJSONArray("pool") ?: return emptyList()
            return (0 until a.length()).map { a.getJSONObject(it) }.map { p ->
                val cats = p.optJSONArray("cats")?.let { c -> (0 until c.length()).map { c.getString(it) } } ?: emptyList()
                Photo(p.optString("id"), p.optLong("at"), p.optBoolean("digital"), cats, p.optString("camera"))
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

        /// The photo the widget [id] shows now (or the newest in the pool),
        /// its file, date and camera: for the settings' preview.
        fun previewPhoto(context: Context, id: Int): Triple<File, Long, String>? {
            val json = context.getSharedPreferences("darkroom_widget", Context.MODE_PRIVATE).getString("json", null)
            val dir = File(context.filesDir, "widget_pool")
            val list = (try { pool(json) } catch (e: Exception) { emptyList() })
                .filter { File(dir, "${it.id}.jpg").exists() }
            val pick = list.firstOrNull { it.id == prefs(context).getString("$id.pick", null) }
                ?: list.maxByOrNull { it.at } ?: return null
            return Triple(File(dir, "${pick.id}.jpg"), pick.at, pick.camera)
        }

        /// What the widget will look like in [style]: drawn as the home
        /// screen draws it, [sizeDp] square.
        fun previewBitmap(context: Context, photo: Triple<File, Long, String>?, style: String, showDate: Boolean, sizeDp: Int): Bitmap {
            val d = context.resources.displayMetrics.density
            val n = (sizeDp * d).toInt()
            val out = Bitmap.createBitmap(n, n, Bitmap.Config.ARGB_8888)
            val c = Canvas(out)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
            val src = photo?.first?.let { BitmapFactory.decodeFile(it.path) }
            val date = Date(photo?.second ?: System.currentTimeMillis())
            fun cover(b: Bitmap, dst: RectF) {
                val s = maxOf(dst.width() / b.width, dst.height() / b.height)
                val sw = dst.width() / s
                val sh = dst.height() / s
                val sx = (b.width - sw) / 2
                val sy = (b.height - sh) / 2
                c.drawBitmap(b, android.graphics.Rect(sx.toInt(), sy.toInt(), (sx + sw).toInt(), (sy + sh).toInt()), dst, paint)
            }
            fun placeholder(dst: RectF) {
                paint.shader = android.graphics.LinearGradient(
                    0f, dst.top, 0f, dst.bottom,
                    intArrayOf(Color.rgb(246, 207, 138), Color.rgb(228, 138, 78), Color.rgb(109, 59, 76), Color.rgb(30, 26, 42)),
                    null, android.graphics.Shader.TileMode.CLAMP,
                )
                c.drawRect(dst, paint)
                paint.shader = null
            }
            val full = RectF(0f, 0f, n.toFloat(), n.toFloat())
            val clip = android.graphics.Path()
            if (style == "print") {
                clip.addRoundRect(full, 20 * d, 20 * d, android.graphics.Path.Direction.CW)
                c.clipPath(clip)
                c.drawColor(Color.rgb(243, 238, 230))
                val inner = RectF(9 * d, 9 * d, n - 9 * d, n - 32 * d)
                c.save()
                c.clipRect(inner)
                if (src != null) cover(src, inner) else placeholder(inner)
                c.restore()
                if (showDate) {
                    paint.color = Color.rgb(74, 63, 53)
                    paint.textSize = 14 * d
                    paint.typeface = android.graphics.Typeface.create(android.graphics.Typeface.SERIF, android.graphics.Typeface.ITALIC)
                    c.drawText(SimpleDateFormat("MMM d ''yy", Locale.getDefault()).format(date), 12 * d, n - 12 * d, paint)
                }
            } else {
                clip.addRoundRect(full, 24 * d, 24 * d, android.graphics.Path.Direction.CW)
                c.clipPath(clip)
                if (src != null) cover(src, full) else placeholder(full)
                if (showDate && style == "clean") {
                    paint.shader = android.graphics.LinearGradient(0f, n - 64 * d, 0f, n.toFloat(), Color.TRANSPARENT, Color.argb(166, 0, 0, 0), android.graphics.Shader.TileMode.CLAMP)
                    c.drawRect(0f, n - 64 * d, n.toFloat(), n.toFloat(), paint)
                    paint.shader = null
                    paint.color = Color.WHITE
                    paint.typeface = android.graphics.Typeface.DEFAULT_BOLD
                    paint.textSize = 13 * d
                    c.drawText(SimpleDateFormat("EEEE, MMM d", Locale.getDefault()).format(date), 13 * d, n - (if (photo?.third.isNullOrEmpty()) 12 else 26) * d, paint)
                    if (!photo?.third.isNullOrEmpty()) {
                        paint.typeface = android.graphics.Typeface.DEFAULT
                        paint.textSize = 11 * d
                        paint.alpha = 204
                        c.drawText(photo!!.third, 13 * d, n - 11 * d, paint)
                        paint.alpha = 255
                    }
                } else if (showDate) {
                    paint.typeface = android.graphics.Typeface.MONOSPACE
                    paint.textSize = 17 * d
                    paint.color = Color.rgb(255, 154, 46)
                    paint.setShadowLayer(6 * d, 0f, 0f, Color.argb(179, 255, 122, 0))
                    val t = SimpleDateFormat("''yy MM dd", Locale.US).format(date)
                    c.drawText(t, n - 12 * d - paint.measureText(t), n - 10 * d, paint)
                    paint.clearShadowLayer()
                }
            }
            src?.recycle()
            return out
        }

        fun draw(context: Context, manager: AppWidgetManager, id: Int) {
            val p = prefs(context)
            val every = p.getString("$id.every", "day")!!
            val source = p.getString("$id.source", "everything")!!
            val style = p.getString("$id.style", "stamp")!!
            val showDate = p.getBoolean("$id.date", true)
            val json = context.getSharedPreferences("darkroom_widget", Context.MODE_PRIVATE).getString("json", null)
            val dir = File(context.filesDir, "widget_pool")
            val list = try {
                pool(json).filter { (source == "everything" || source in it.cats) && File(dir, "${it.id}.jpg").exists() }
            } catch (e: Exception) {
                emptyList()
            }
            val views = RemoteViews(context.packageName, if (style == "print") R.layout.widget_photo_print else R.layout.widget_photo)
            if (list.isEmpty()) {
                views.setViewVisibility(R.id.photo_empty, View.VISIBLE)
                views.setViewVisibility(R.id.photo_image, View.GONE)
                views.setViewVisibility(R.id.photo_stamp, View.GONE)
                views.setViewVisibility(R.id.photo_clean, View.GONE)
                views.setViewVisibility(R.id.photo_hand, View.GONE)
                views.setOnClickPendingIntent(R.id.photo_root, link(context, "camera", 4000 + id))
                manager.updateAppWidget(id, views)
                return
            }
            // time for a new one?
            val now = System.currentTimeMillis()
            var pick = list.firstOrNull { it.id == p.getString("$id.pick", null) }
            val next = p.getLong("$id.next", 0)
            if (pick == null || now >= next || p.getString("$id.for", "") != "$every/$source") {
                val others = list.filter { it.id != pick?.id }.ifEmpty { list }
                pick = others[Random.nextInt(others.size)]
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
                p.edit().putString("$id.pick", pick.id).putLong("$id.next", nextAt).putString("$id.for", "$every/$source").apply()
            }
            val photo = pick!!
            views.setViewVisibility(R.id.photo_empty, View.GONE)
            views.setViewVisibility(R.id.photo_image, View.VISIBLE)
            BitmapFactory.decodeFile(File(dir, "${photo.id}.jpg").path)?.let { views.setImageViewBitmap(R.id.photo_image, it) }
            val date = Date(photo.at)
            views.setViewVisibility(R.id.photo_stamp, if (showDate && style == "stamp") View.VISIBLE else View.GONE)
            views.setTextViewText(R.id.photo_stamp, SimpleDateFormat("''yy MM dd", Locale.US).format(date))
            views.setViewVisibility(R.id.photo_clean, if (showDate && style == "clean") View.VISIBLE else View.GONE)
            views.setTextViewText(R.id.photo_clean_date, SimpleDateFormat("EEEE, MMM d", Locale.getDefault()).format(date))
            views.setTextViewText(R.id.photo_clean_camera, photo.camera)
            views.setViewVisibility(R.id.photo_hand, if (showDate && style == "print") View.VISIBLE else View.INVISIBLE)
            views.setTextViewText(R.id.photo_hand, SimpleDateFormat("MMM d ''yy", Locale.getDefault()).format(date))
            views.setOnClickPendingIntent(
                R.id.photo_root,
                link(context, if (photo.digital) "photo/${photo.id}" else "print/${photo.id}", 4000 + id),
            )
            manager.updateAppWidget(id, views)
        }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) draw(context, manager, id)
    }

    override fun onDeleted(context: Context, ids: IntArray) {
        val e = prefs(context).edit()
        for (id in ids) for (k in listOf("every", "source", "style", "date", "pick", "next", "for")) e.remove("$id.$k")
        e.apply()
    }
}
