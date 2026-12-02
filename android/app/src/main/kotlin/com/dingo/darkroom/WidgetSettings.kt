package com.dingo.darkroom

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.Switch
import android.widget.TextView

// The widgets' settings screens (when one is added, and long-press >
// settings): Darkroom's own dark look, not stock Android. A title in the
// app's condensed type, the widget's preview, then each choice as a row of
// pills, switches as rows, and a big Done.
abstract class WidgetSettingsScreen : Activity() {
    protected var widget = AppWidgetManager.INVALID_APPWIDGET_ID
    protected val dp by lazy { resources.displayMetrics.density }

    companion object {
        val paper = Color.rgb(14, 14, 18)
        val card = Color.rgb(26, 26, 32)
        val line = Color.rgb(44, 44, 52)
        val ink = Color.rgb(243, 238, 230)
        val muted = Color.rgb(156, 151, 143)
        val accent = Color.rgb(255, 90, 79)
    }

    private fun font(condensed: Boolean): Typeface = try {
        if (Build.VERSION.SDK_INT >= 26) resources.getFont(if (condensed) R.font.barlow_condensed_semibold else R.font.barlow_semicondensed_medium)
        else Typeface.DEFAULT
    } catch (e: Exception) {
        Typeface.DEFAULT
    }

    protected val column by lazy {
        LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding((22 * dp).toInt(), (20 * dp).toInt(), (22 * dp).toInt(), (28 * dp).toInt())
        }
    }

    abstract fun build()
    abstract fun save()

    override fun onCreate(saved: Bundle?) {
        super.onCreate(saved)
        widget = intent?.extras?.getInt(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
            ?: AppWidgetManager.INVALID_APPWIDGET_ID
        setResult(RESULT_CANCELED, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widget))
        if (widget == AppWidgetManager.INVALID_APPWIDGET_ID) return finish()
        window.statusBarColor = paper
        window.navigationBarColor = paper
        build()
        column.addView(TextView(this).apply {
            text = "Done"
            gravity = Gravity.CENTER
            textSize = 17f
            typeface = font(false)
            setTextColor(Color.WHITE)
            background = GradientDrawable().apply { setColor(accent); cornerRadius = 16 * dp }
            setPadding(0, (15 * dp).toInt(), 0, (15 * dp).toInt())
            setOnClickListener {
                save()
                setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widget))
                finish()
            }
        }, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = (28 * dp).toInt()
        })
        val scroll = ScrollView(this).apply {
            setBackgroundColor(paper)
            isFillViewport = true
            addView(column)
            // (clear of the status bar and the gesture bar, however the phone draws them)
            setOnApplyWindowInsetsListener { v, insets ->
                @Suppress("DEPRECATION")
                v.setPadding(0, insets.systemWindowInsetTop, 0, insets.systemWindowInsetBottom)
                insets
            }
            fitsSystemWindows = false
        }
        setContentView(scroll)
    }

    protected fun title(main: String, sub: String) {
        column.addView(TextView(this).apply {
            text = "DARKROOM"
            textSize = 11f
            letterSpacing = 0.15f
            typeface = font(false)
            setTextColor(accent)
        })
        column.addView(TextView(this).apply {
            text = main
            textSize = 32f
            typeface = font(true)
            setTextColor(ink)
            setPadding(0, (2 * dp).toInt(), 0, 0)
        })
        column.addView(TextView(this).apply {
            text = sub
            textSize = 14f
            typeface = font(false)
            setTextColor(muted)
            setPadding(0, (2 * dp).toInt(), 0, (8 * dp).toInt())
        })
    }

    /// The preview: a picture on a soft home-screen-like backdrop.
    protected fun preview(): ImageView {
        val image = ImageView(this).apply { scaleType = ImageView.ScaleType.FIT_CENTER; elevation = 10 * dp }
        val back = FrameLayout(this).apply {
            background = GradientDrawable(
                GradientDrawable.Orientation.TL_BR,
                intArrayOf(Color.rgb(75, 91, 125), Color.rgb(38, 48, 67)),
            ).apply { cornerRadius = 26 * dp }
            setPadding((28 * dp).toInt(), (28 * dp).toInt(), (28 * dp).toInt(), (28 * dp).toInt())
            addView(image, FrameLayout.LayoutParams((170 * dp).toInt(), (170 * dp).toInt(), Gravity.CENTER))
        }
        column.addView(back, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, (226 * dp).toInt()).apply {
            topMargin = (12 * dp).toInt()
            bottomMargin = (6 * dp).toInt()
        })
        return image
    }

    private fun label(t: String) {
        column.addView(TextView(this).apply {
            text = t.uppercase()
            textSize = 11f
            letterSpacing = 0.12f
            typeface = font(false)
            setTextColor(muted)
            setPadding((4 * dp).toInt(), (22 * dp).toInt(), 0, (8 * dp).toInt())
        })
    }

    /// One choice as pills (wrapping to rows of [perRow]); [onPick] with the
    /// key picked.
    protected fun pills(name: String, options: List<Pair<String, String>>, current: String, perRow: Int = 3, onPick: (String) -> Unit) {
        label(name)
        val views = mutableListOf<TextView>()
        fun paint(selected: String) {
            for (v in views) {
                val on = v.tag == selected
                v.background = GradientDrawable().apply {
                    cornerRadius = 12 * dp
                    setColor(if (on) ink else card)
                    if (!on) setStroke((1 * dp).toInt(), line)
                }
                v.setTextColor(if (on) paper else ink)
            }
        }
        for (rowStart in options.indices step perRow) {
            val row = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
            for ((i, o) in options.drop(rowStart).take(perRow).withIndex()) {
                val v = TextView(this).apply {
                    tag = o.first
                    text = o.second
                    gravity = Gravity.CENTER
                    textSize = 14f
                    typeface = font(false)
                    setPadding((6 * dp).toInt(), (12 * dp).toInt(), (6 * dp).toInt(), (12 * dp).toInt())
                    setOnClickListener {
                        paint(o.first)
                        onPick(o.first)
                    }
                }
                views.add(v)
                row.addView(v, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                    if (i > 0) marginStart = (8 * dp).toInt()
                })
            }
            // (a short last row keeps the pills the same width)
            repeat(perRow - minOf(perRow, options.size - rowStart)) {
                row.addView(View(this), LinearLayout.LayoutParams(0, 1, 1f).apply { marginStart = (8 * dp).toInt() })
            }
            column.addView(row, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
                if (rowStart > 0) topMargin = (8 * dp).toInt()
            })
        }
        paint(current)
    }

    /// A button as a row on a card (an arrow at its end).
    protected fun action(name: String, sub: String?, onTap: () -> Unit) {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable().apply { setColor(card); cornerRadius = 14 * dp }
            setPadding((16 * dp).toInt(), (12 * dp).toInt(), (12 * dp).toInt(), (12 * dp).toInt())
            isClickable = true
        }
        val text = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        text.addView(TextView(this).apply { this.text = name; textSize = 15f; typeface = font(false); setTextColor(ink) })
        if (sub != null) text.addView(TextView(this).apply { this.text = sub; textSize = 12f; typeface = font(false); setTextColor(muted) })
        row.addView(text, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        row.addView(android.widget.ImageView(this).apply {
            setImageResource(R.drawable.widget_shuffle_arrow)
            setColorFilter(ink)
        }, LinearLayout.LayoutParams((22 * dp).toInt(), (22 * dp).toInt()))
        row.setOnClickListener { onTap() }
        column.addView(row, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = (14 * dp).toInt()
        })
    }

    /// A switch as a row on a card.
    protected fun toggle(name: String, sub: String?, on: Boolean, onChange: (Boolean) -> Unit) {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = GradientDrawable().apply { setColor(card); cornerRadius = 14 * dp }
            setPadding((16 * dp).toInt(), (12 * dp).toInt(), (12 * dp).toInt(), (12 * dp).toInt())
        }
        val text = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        text.addView(TextView(this).apply { this.text = name; textSize = 15f; typeface = font(false); setTextColor(ink) })
        if (sub != null) text.addView(TextView(this).apply { this.text = sub; textSize = 12f; typeface = font(false); setTextColor(muted) })
        row.addView(text, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
        val sw = Switch(this).apply {
            isChecked = on
            val states = arrayOf(intArrayOf(android.R.attr.state_checked), intArrayOf())
            thumbTintList = ColorStateList(states, intArrayOf(Color.WHITE, Color.rgb(200, 196, 190)))
            trackTintList = ColorStateList(states, intArrayOf(accent, line))
            setOnCheckedChangeListener { _, v -> onChange(v) }
        }
        row.addView(sw)
        row.setOnClickListener { sw.toggle() }
        column.addView(row, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply {
            topMargin = (22 * dp).toInt()
        })
    }
}

/// The photo widget's choices, with a preview of what it will show.
class PhotoWidgetSettings : WidgetSettingsScreen() {
    private lateinit var every: String
    private lateinit var source: String
    private lateinit var style: String
    private var date = true
    private var collage = true
    private lateinit var image: ImageView

    private fun refresh() {
        image.setImageBitmap(PhotoWidget.preview(this, widget, style, date, collage, source, if (collage) 220 else 170))
    }

    override fun build() {
        val p = PhotoWidget.prefs(this)
        every = p.getString("$widget.every", "day")!!
        source = p.getString("$widget.source", "everything")!!
        style = p.getString("$widget.style", "stamp")!!
        date = p.getBoolean("$widget.date", true)
        collage = p.getBoolean("$widget.collage", true)
        title("Photo widget", "One of your photos, changing now and then.")
        image = preview()
        refresh()
        // (another photo now: on the widget at once, and in the preview)
        action("Show another photo", "Picks a new one now") {
            PhotoWidget.prefs(this).edit().putLong("$widget.next", 0).apply()
            PhotoWidget.draw(this, AppWidgetManager.getInstance(this), widget)
            refresh()
        }
        pills("Style", listOf("stamp" to "Date stamp", "print" to "Print", "clean" to "Clean"), style) { style = it; refresh() }
        pills("New photo", listOf("hour" to "Every hour", "day" to "Every day", "random" to "Random"), every) { every = it }
        pills(
            "Photos from",
            listOf("everything" to "Everything", "film" to "Film prints", "digital" to "Digital", "favourites" to "Favourites", "party" to "Party Rolls"),
            source,
        ) { source = it; refresh() }
        toggle("Show the date", null, date) { date = it; refresh() }
        toggle("Collage when it's big", "Three or four photos together on a large widget", collage) { collage = it; refresh() }
    }

    override fun save() {
        PhotoWidget.prefs(this).edit()
            .putString("$widget.every", every)
            .putString("$widget.source", source)
            .putString("$widget.style", style)
            .putBoolean("$widget.date", date)
            .putBoolean("$widget.collage", collage)
            .apply()
        PhotoWidget.draw(this, AppWidgetManager.getInstance(this), widget)
    }
}

/// The main widget's choices.
class DarkroomWidgetSettings : WidgetSettingsScreen() {
    private var party = true
    private lateinit var cameras: String
    private lateinit var idle: String

    override fun build() {
        val o = DarkroomWidget.options(this, widget)
        party = o.party
        cameras = o.cameras
        idle = o.idle
        title("Darkroom widget", "What's developing, and your cameras.")
        toggle("Party Roll when you're at one", "Its photos and hours, instead of your own", party) { party = it }
        pills("Cameras (wide widget)", listOf("used" to "Most used", "recent" to "Used last", "none" to "None"), cameras) { cameras = it }
        pills("When nothing's developing", listOf("print" to "Latest print", "board" to "Board count"), idle, perRow = 2) { idle = it }
    }

    override fun save() {
        getSharedPreferences("darkroom_widget", MODE_PRIVATE).edit()
            .putBoolean("w$widget.party", party)
            .putString("w$widget.cameras", cameras)
            .putString("w$widget.idle", idle)
            .apply()
        DarkroomWidget.redraw(this, widget)
    }
}
