package com.dingo.darkroom

import android.app.Activity
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.RadioGroup
import android.widget.RemoteViews
import android.widget.ScrollView
import android.widget.Switch
import android.widget.TextView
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

        private class Photo(val id: String, val at: Long, val digital: Boolean, val cats: List<String>, val camera: String)

        private fun pool(json: String?): List<Photo> {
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

/// The photo widget's choices: when it's added, and long-press > settings.
class PhotoWidgetSettings : Activity() {
    private var widget = AppWidgetManager.INVALID_APPWIDGET_ID

    override fun onCreate(saved: Bundle?) {
        super.onCreate(saved)
        widget = intent?.extras?.getInt(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
            ?: AppWidgetManager.INVALID_APPWIDGET_ID
        setResult(RESULT_CANCELED, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widget))
        if (widget == AppWidgetManager.INVALID_APPWIDGET_ID) return finish()
        val p = PhotoWidget.prefs(this)
        val dp = resources.displayMetrics.density
        val ink = Color.rgb(238, 238, 238)
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding((22 * dp).toInt(), (28 * dp).toInt(), (22 * dp).toInt(), (22 * dp).toInt())
            setBackgroundColor(Color.rgb(28, 28, 33))
        }
        fun label(t: String, size: Float = 13f, top: Int = 18) = TextView(this).apply {
            text = t; textSize = size; setTextColor(if (size > 14) ink else Color.rgb(154, 156, 166))
            setPadding(0, (top * dp).toInt(), 0, (4 * dp).toInt())
        }
        fun group(key: String, def: String, options: List<Pair<String, String>>): RadioGroup {
            val g = RadioGroup(this)
            val current = p.getString("$widget.$key", def)
            for ((i, o) in options.withIndex()) {
                g.addView(RadioButton(this).apply {
                    id = View.generateViewId(); text = o.second; tag = o.first; setTextColor(ink); textSize = 15f
                    isChecked = o.first == current
                })
            }
            return g
        }
        col.addView(label("Darkroom photo", 20f, 0))
        col.addView(label("A photo of yours, now and then", 13f, 2))
        col.addView(label("New photo"))
        val every = group("every", "day", listOf("hour" to "Every hour", "day" to "Every day", "random" to "Random (1 to 24 hours)"))
        col.addView(every)
        col.addView(label("Photos from"))
        val source = group(
            "source", "everything",
            listOf("everything" to "Everything", "film" to "Film prints", "digital" to "Digital photos", "favourites" to "Favourites", "party" to "Party Rolls"),
        )
        col.addView(source)
        col.addView(label("Style"))
        val style = group("style", "stamp", listOf("stamp" to "Date stamp", "print" to "Print", "clean" to "Clean"))
        col.addView(style)
        val date = Switch(this).apply {
            text = "Show the date"; setTextColor(ink); textSize = 15f
            isChecked = p.getBoolean("$widget.date", true)
            setPadding(0, (16 * dp).toInt(), 0, 0)
        }
        col.addView(date)
        col.addView(Button(this).apply {
            text = "Done"
            setOnClickListener {
                fun chosen(g: RadioGroup) = g.findViewById<RadioButton>(g.checkedRadioButtonId)?.tag as? String
                p.edit()
                    .putString("$widget.every", chosen(every) ?: "day")
                    .putString("$widget.source", chosen(source) ?: "everything")
                    .putString("$widget.style", chosen(style) ?: "stamp")
                    .putBoolean("$widget.date", date.isChecked)
                    .apply()
                PhotoWidget.draw(this@PhotoWidgetSettings, AppWidgetManager.getInstance(this@PhotoWidgetSettings), widget)
                setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widget))
                finish()
            }
        }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = (20 * dp).toInt()
        })
        setContentView(ScrollView(this).apply { setBackgroundColor(Color.rgb(28, 28, 33)); addView(col) })
    }
}
