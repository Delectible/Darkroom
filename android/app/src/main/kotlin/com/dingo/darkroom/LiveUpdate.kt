package com.dingo.darkroom

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Build
import org.json.JSONObject

// Darkroom's Live Update (Android 16 promotes it to the lock screen and a
// chip in the status bar; older Android shows it as an ongoing notification):
//
//  * at a Party Roll: the party, its photos, how long it's open (a bar of
//    the party's time gone), with Party Info and View photos;
//  * else, prints developing: how many, the time left for the next one in
//    the text (a bar filling till it's out).
//
// Nothing going on: no notification. Drawn from what the app shares with the
// widgets (DarkroomWidget's saved JSON), whenever they're redrawn (the app's
// changes, and DarkroomWidget.tickLive while one is up: every 5-60 s).
object LiveUpdate {
    private const val CHANNEL = "live"
    private const val ID = 7301

    /// Whether one is showing now (the widget's alarm comes back each minute then).
    fun active(json: String?, now: Long): Boolean {
        if (json == null) return false
        return try {
            val o = JSONObject(json)
            if (!o.optBoolean("live", true)) return false
            val party = o.optJSONObject("party")
            (party != null && now < party.optLong("ends")) ||
                (o.optJSONArray("ready")?.let { a -> (0 until a.length()).any { a.getLong(it) > now } } ?: false)
        } catch (e: Exception) {
            false
        }
    }

    /// When the bar should next move on (null: nothing showing): often enough
    /// that it steps about 2% at a time (every 5 s to every minute, never
    /// sooner than [minStep]: Android's alarm allowance, DarkroomWidget
    /// .tickLive), and at the countdown's end (the next print, or the
    /// notification goes).
    fun nextTick(json: String?, now: Long, minStep: Long = 5_000L): Long? {
        if (!active(json, now)) return null
        return try {
            val o = JSONObject(json!!)
            val party = o.optJSONObject("party")?.takeIf { now < it.optLong("ends") }
            val (from, to) = if (party != null) {
                party.optLong("starts") to party.optLong("ends")
            } else {
                val ready = o.optJSONArray("ready")?.let { a -> (0 until a.length()).map { a.getLong(it) } } ?: emptyList()
                val started = o.optJSONArray("started")?.let { a -> (0 until a.length()).map { a.getLong(it) } } ?: emptyList()
                val next = ready.withIndex().filter { it.value > now }.minByOrNull { it.value } ?: return null
                (started.getOrNull(next.index) ?: (next.value - 5 * 60_000)) to next.value
            }
            val step = maxOf(((to - from) / 50).coerceIn(5_000L, 60_000L), minStep)
            minOf(now + step, to)
        } catch (e: Exception) {
            null
        }
    }

    fun update(context: Context, json: String?) {
        val nm = context.getSystemService(NotificationManager::class.java) ?: return
        val now = System.currentTimeMillis()
        val built = try {
            json?.let { build(context, JSONObject(it), now) }
        } catch (e: Exception) {
            null
        }
        try {
            if (built == null) nm.cancel(ID) else {
                channel(nm)
                nm.notify(ID, built)
            }
        } catch (e: SecurityException) {
            // (no notification permission)
        }
    }

    private fun channel(nm: NotificationManager) {
        if (nm.getNotificationChannel(CHANNEL) != null) return
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL, "Developing and Party Roll", NotificationManager.IMPORTANCE_LOW).apply {
                description = "What's developing, and the Party Roll you're at, on the lock screen."
                setShowBadge(false)
            },
        )
    }

    private fun link(context: Context, route: String, code: Int): PendingIntent {
        val intent = (context.packageManager.getLaunchIntentForPackage(context.packageName) ?: Intent())
            .setAction(Intent.ACTION_VIEW)
            .setData(Uri.parse("darkroom://open/$route"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(
            context, code, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun glyph(look: String) = when (look) {
        "eyeless" -> R.drawable.ic_stat_eyeless
        "instant" -> R.drawable.ic_stat_instant
        "lens" -> R.drawable.ic_stat_lens
        else -> R.drawable.ic_stat_darkroom
    }

    /// "3h", "40m", "2d"
    /// Time left for the chip: minutes rounded up (never "0m"), hours with
    /// their minutes under 10 h ("1h20m", not a flat "1h" for 1 h 59 m).
    internal fun left(ms: Long): String {
        val m = ((ms + 59_999) / 60_000).coerceAtLeast(1)
        return when {
            m >= 48 * 60 -> "${m / (24 * 60)}d"
            m >= 10 * 60 -> "${m / 60}h"
            m >= 60 -> if (m % 60 == 0L) "${m / 60}h" else "${m / 60}h${"%02d".format(m % 60)}m"
            else -> "${m}m"
        }
    }

    /// "under a minute", "4 min", "1 h 20 min", "3 h": the developing
    /// notification's time left, minutes rounded up.
    internal fun readyIn(ms: Long): String {
        if (ms < 60_000) return "under a minute"
        val m = (ms + 59_999) / 60_000
        return when {
            m < 60 -> "$m min"
            m % 60 == 0L || m >= 10 * 60 -> "${m / 60} h"
            else -> "${m / 60} h ${m % 60} min"
        }
    }

    /// The bar: how much of the party's time has gone (start to end).
    internal fun partyGone(now: Long, starts: Long, ends: Long): Double =
        if (now <= starts || ends <= starts) 0.0 else ((now - starts).toDouble() / (ends - starts)).coerceIn(0.0, 1.0)

    private fun build(context: Context, o: JSONObject, now: Long): Notification? {
        // (switched off in Settings)
        if (!o.optBoolean("live", true)) return null
        val b = Notification.Builder(context, CHANNEL)
            .setSmallIcon(glyph(o.optString("look", "classic")))
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setVisibility(Notification.VISIBILITY_PUBLIC)

        val party = o.optJSONObject("party")?.takeIf { now < it.optLong("ends") }
        if (party != null) {
            val id = party.optString("id")
            val starts = party.optLong("starts")
            val ends = party.optLong("ends")
            val open = now >= starts
            val shots = party.optInt("shots")
            b.setContentTitle(party.optString("name"))
                .setContentText(
                    if (open) "$shots ${party.optString("label")} · ${party.optString("live").replaceFirstChar { it.lowercase() }}"
                    else party.optString("opens"),
                )
                .setColor(Color.rgb(242, 193, 78))
                .setContentIntent(link(context, "partyinfo/$id", 20))
                .addAction(Notification.Action.Builder(null, "Party Info", link(context, "partyinfo/$id", 21)).build())
                .addAction(Notification.Action.Builder(null, "View photos", link(context, "partyphotos/$id", 22)).build())
            if (open) {
                // (a countdown to the end that ticks by itself, exact between
                // the minute redraws that move the bar)
                b.setWhen(ends).setShowWhen(true).setUsesChronometer(true)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) b.setChronometerCountDown(true)
                // (gone when the party ends, never counting past it)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) b.setTimeoutAfter((ends - now).coerceAtLeast(1))
            }
            promote(b, if (open) "$shots · ${left(ends - now)}" else "soon", partyGone(now, starts, ends), Color.rgb(242, 193, 78))
            return b.build()
        }

        val ready = o.optJSONArray("ready")?.let { a -> (0 until a.length()).map { a.getLong(it) } } ?: emptyList()
        val started = o.optJSONArray("started")?.let { a -> (0 until a.length()).map { a.getLong(it) } } ?: emptyList()
        val pending = ready.withIndex().filter { it.value > now }
        if (pending.isEmpty()) return null
        val next = pending.minByOrNull { it.value }!!
        val from = started.getOrNull(next.index) ?: (next.value - 5 * 60_000)
        val n = pending.size
        // The time left in the text itself (rounded up to the minute, redrawn
        // with each move of the bar, every 5-60 s), no ticking clock in the
        // header: a notification can't tick inside its text.
        b.setContentTitle(if (n == 1) "1 photo developing" else "$n photos developing")
            .setContentText("Next one ready in ${readyIn(next.value - now)}")
            .setSubText(null)
            .setColor(Color.rgb(255, 90, 79))
            .setContentIntent(link(context, "corkboard", 23))
        // Gone the moment the countdown ends, even if the app hasn't finished
        // the print yet (no counting into overtime); with more to come, the
        // bar's tick at that moment posts it again for the next one.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) b.setTimeoutAfter((next.value - now).coerceAtLeast(1))
        val frac = if (next.value > from) (now - from).toDouble() / (next.value - from) else 0.0
        promote(b, "$n · ${left(next.value - now)}", frac, Color.rgb(255, 90, 79))
        return b.build()
    }

    /// Android 16: the progress style, the status bar chip's text, and the
    /// ask to be promoted to a Live Update. Older: a plain progress bar.
    private fun promote(b: Notification.Builder, chip: String, frac: Double, color: Int) {
        val p = (frac.coerceIn(0.0, 1.0) * 1000).toInt()
        if (Build.VERSION.SDK_INT >= 36) {
            b.setStyle(
                Notification.ProgressStyle()
                    .setProgressSegments(listOf(Notification.ProgressStyle.Segment(1000).setColor(color)))
                    .setProgress(p),
            )
            // (by name: newer than the SDK the app builds with)
            try {
                Notification.Builder::class.java.getMethod("setShortCriticalText", String::class.java).invoke(b, chip)
            } catch (e: Exception) {
            }
            b.extras.putBoolean("android.requestPromotedOngoing", true)
        } else {
            b.setProgress(1000, p, false)
        }
    }
}
