package com.dingo.darkroom

import android.content.Context
import android.media.AudioAttributes
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/// darkroom/haptics: Darkroom's own haptic moments (lib/core/device/haptics.dart).
/// Android 12+ with the primitives a moment uses: a composition of them
/// (clicks, ticks, thuds, rises), timed as written. Otherwise a waveform
/// from the beats when the motor can vary its strength, else the nearest
/// built-in click. Played as touch feedback, so the phone's own "touch
/// feedback" setting still applies.
class DarkroomHaptics(context: Context) {
    private val vibrator: Vibrator? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            context.getSystemService(VibratorManager::class.java)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }

    /// name -> beats [at, intensity, sharpness, ms, to (-1: none)]
    private val beats = HashMap<String, List<DoubleArray>>()

    /// name -> primitives (id, scale, at ms)
    private val prims = HashMap<String, List<Triple<Int, Float, Int>>>()

    private val usable: Boolean
        get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && vibrator?.hasVibrator() == true

    private val kind: String
        get() = when {
            !usable -> "none"
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                vibrator!!.arePrimitivesSupported(VibrationEffect.Composition.PRIMITIVE_CLICK).all { it } -> "primitives"
            vibrator!!.hasAmplitudeControl() -> "waveform"
            else -> "basic"
        }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "caps" -> result.success(mapOf("kind" to kind, "missing" to missing()))
            "define" -> {
                beats.clear()
                prims.clear()
                val all = call.arguments as? Map<*, *> ?: return result.success(0)
                for ((name, value) in all) {
                    val m = value as? Map<*, *> ?: continue
                    val n = name as? String ?: continue
                    beats[n] = (m["events"] as? List<*>).orEmpty().mapNotNull { e ->
                        (e as? List<*>)?.map { (it as? Number)?.toDouble() ?: 0.0 }?.toDoubleArray()
                    }
                    prims[n] = (m["android"] as? List<*>).orEmpty().mapNotNull { p ->
                        val l = p as? List<*> ?: return@mapNotNull null
                        val id = primitive(l.getOrNull(0) as? String) ?: return@mapNotNull null
                        Triple(id, (l.getOrNull(1) as? Number)?.toFloat() ?: 1f, (l.getOrNull(2) as? Number)?.toInt() ?: 0)
                    }
                }
                result.success(beats.size)
            }
            "warm" -> result.success(null)
            "play" -> {
                val name = call.argument<String>("n")
                val scale = call.argument<Double>("s") ?: 1.0
                result.success(name != null && play(name, scale.toFloat()))
            }
            else -> result.notImplemented()
        }
    }

    private fun play(name: String, scale: Float): Boolean {
        if (!usable) return false
        val v = vibrator ?: return false
        val effect = composed(name, scale) ?: waveform(name, scale) ?: basic(name, scale) ?: return false
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                v.vibrate(effect, VibrationAttributes.createForUsage(VibrationAttributes.USAGE_TOUCH))
            } else {
                @Suppress("DEPRECATION")
                v.vibrate(
                    effect,
                    AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION).build(),
                )
            }
        } catch (e: Exception) {
            return false
        }
        return true
    }

    /// The primitives in a row: each starts at its time, or right after the
    /// one before ends if that's later.
    private fun composed(name: String, scale: Float): VibrationEffect? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return null
        val list = prims[name]?.takeIf { it.isNotEmpty() } ?: return null
        val v = vibrator ?: return null
        val ids = list.map { it.first }.toIntArray()
        if (!v.arePrimitivesSupported(*ids).all { it }) return null
        val durations = v.getPrimitiveDurations(*ids)
        val c = VibrationEffect.startComposition()
        var end = 0
        for ((i, p) in list.withIndex()) {
            val start = maxOf(end, p.third)
            c.addPrimitive(p.first, (p.second * scale).coerceIn(0f, 1f), start - end)
            end = start + durations[i]
        }
        return try {
            c.compose()
        } catch (e: Exception) {
            null
        }
    }

    /// The beats as a strength-over-time waveform: taps a short pulse (shorter
    /// when sharp), hums in 20 ms steps.
    private fun waveform(name: String, scale: Float): VibrationEffect? {
        val v = vibrator ?: return null
        if (!v.hasAmplitudeControl()) return null
        val list = beats[name]?.sortedBy { it[0] }?.takeIf { it.isNotEmpty() } ?: return null
        val times = ArrayList<Long>()
        val amps = ArrayList<Int>()
        var now = 0.0
        fun amp(x: Double) = (x * scale * 255).toInt().coerceIn(0, 255)
        fun add(ms: Double, a: Int) {
            if (ms < 1) return
            times.add(ms.toLong())
            amps.add(a)
            now += ms.toLong()
        }
        for (b in list) {
            if (b[0] > now) add(b[0] - now, 0)
            if (b[3] <= 0) {
                add(if (b[2] >= 0.5) 10.0 else 18.0, maxOf(1, amp(b[1])))
            } else {
                val to = if (b[4] < 0) b[1] else b[4]
                val steps = maxOf(1, (b[3] / 20).toInt())
                for (s in 0 until steps) {
                    add(b[3] / steps, amp(b[1] + (to - b[1]) * (s + 0.5) / steps))
                }
            }
        }
        if (times.isEmpty()) return null
        return VibrationEffect.createWaveform(times.toLongArray(), amps.toIntArray(), -1)
    }

    /// The nearest built-in click, by the strongest beat.
    private fun basic(name: String, scale: Float): VibrationEffect? {
        val strongest = (beats[name]?.maxOfOrNull { it[1] } ?: return null) * scale
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            return VibrationEffect.createPredefined(
                when {
                    strongest >= 0.75 -> VibrationEffect.EFFECT_HEAVY_CLICK
                    strongest >= 0.4 -> VibrationEffect.EFFECT_CLICK
                    else -> VibrationEffect.EFFECT_TICK
                },
            )
        }
        return VibrationEffect.createOneShot(20, VibrationEffect.DEFAULT_AMPLITUDE)
    }

    /// The primitives this phone can't play (shown in the Lab).
    private fun missing(): List<String> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || !usable) return emptyList()
        val names = listOf("click", "tick", "low_tick", "thud", "spin", "quick_rise", "slow_rise", "quick_fall")
        val ids = names.map { primitive(it)!! }.toIntArray()
        val ok = vibrator!!.arePrimitivesSupported(*ids)
        return names.filterIndexed { i, _ -> !ok[i] }
    }

    private fun primitive(name: String?): Int? = when (name) {
        "click" -> VibrationEffect.Composition.PRIMITIVE_CLICK
        "tick" -> VibrationEffect.Composition.PRIMITIVE_TICK
        "quick_rise" -> VibrationEffect.Composition.PRIMITIVE_QUICK_RISE
        "slow_rise" -> VibrationEffect.Composition.PRIMITIVE_SLOW_RISE
        "quick_fall" -> VibrationEffect.Composition.PRIMITIVE_QUICK_FALL
        "low_tick" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) VibrationEffect.Composition.PRIMITIVE_LOW_TICK else null
        "thud" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) VibrationEffect.Composition.PRIMITIVE_THUD else null
        "spin" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) VibrationEffect.Composition.PRIMITIVE_SPIN else null
        else -> null
    }
}
