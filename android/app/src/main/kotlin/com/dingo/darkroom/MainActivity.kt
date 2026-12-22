package com.dingo.darkroom

import android.Manifest
import android.app.KeyguardManager
import android.content.Intent
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.net.Uri
import android.graphics.Rect
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Environment
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import android.view.KeyEvent
import android.view.Surface
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.math.abs

// Kept in the repo (flutter create only fills in a plain one) for its
// channels:
//  * darkroom/gestures: the camera screen asks Android to keep its back
//    gesture off the strip of edge where the other camera peeks in, so it
//    can be pulled in from the very edge.
//  * darkroom/volume: while the camera is on screen the volume buttons are
//    camera buttons (shutter / zoom); they're taken here, before Android
//    turns them into a volume change, and passed to Dart.
//  * darkroom/crash: Android's record of recent crashes / freezes.
//  * darkroom/battery: the phone's battery level.
//  * darkroom/rotation: whether the phone's auto-rotate is on (and when it
//    changes): the landscape screens only turn when it is.
//  * darkroom/gallery: the names (and ids, for renames) of the files the app saved to a photo
//    album that are still there (deleted ones are offered again).
//  * darkroom/permissions: camera / microphone granted?, ask for one, and
//    open the app's settings page when Android won't ask any more.
//  * darkroom/party: Party Roll's key, invite and events (PartyVault.kt).
//  * darkroom/look: the app icon people picked (Looks.kt). Open: each icon
//    is a launcher entry of its own, a subclass of this activity.
//  * darkroom/widgets: what the home screen widget shows (DarkroomWidget.kt).
// It's also a camera app (the manifest's camera intents): a phone's camera
// shortcut can open it; from the lock screen it asks to unlock first.
open class MainActivity : FlutterActivity() {
    private var permissionResult: MethodChannel.Result? = null

    private var volumeChannel: MethodChannel? = null
    private var captureVolume = false
    private var rotationChannel: MethodChannel? = null
    private var rotationObserver: ContentObserver? = null

    // Launch Timing: where the time before Dart's main goes (ms).
    private var activityAt = -1L
    private var onCreateMs = -1L
    private var pluginsMs = -1L

    companion object {
        /// The video library's native code loading (FFmpeg: tens of MB), ms;
        /// -1 until done. Its plugin loads it as it registers, on the main
        /// thread before Dart starts: started here on its own thread first,
        /// so the engine's own start-up runs alongside it.
        @Volatile var videoLibMs = -1L
        private var videoLibStarted = false

        private const val PERMISSION_REQUEST = 7301
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        val created = android.os.SystemClock.elapsedRealtime()
        activityAt = created - android.os.Process.getStartElapsedRealtime()
        if (!videoLibStarted) {
            videoLibStarted = true
            Thread {
                val t = android.os.SystemClock.elapsedRealtime()
                try {
                    Class.forName("com.antonkarpenko.ffmpegkit.FFmpegKitConfig")
                } catch (e: Throwable) {
                    // (not there or failed: the plugin loads it as before)
                }
                videoLibMs = android.os.SystemClock.elapsedRealtime() - t
            }.apply { name = "video-lib-preload" }.start()
        }
        CrashCatcher.install(filesDir)
        super.onCreate(savedInstanceState)
        onCreateMs = android.os.SystemClock.elapsedRealtime() - created
        // The app turns its own screens (they already look landscape when
        // Android rotates), so no rotate animation. Cross-fade: Android
        // freezes a picture of the screen as it was and fades it into the
        // first landscape frame, which looks the same. Jump-cut and seamless
        // both showed the last portrait frame turned for a frame or two (the
        // page flashed upright as it landed): a Flutter surface can't redraw
        // rotated in step with the display.
        window.attributes = window.attributes.also {
            it.rotationAnimation = WindowManager.LayoutParams.ROTATION_ANIMATION_CROSSFADE
        }
        refreshRate(fast = true)
        cameraShortcut(intent)
        // Android 12+ draws its own splash; fade it into the app's launch
        // curtain (the same rabbit on the same black) instead of cutting.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            splashScreen.setOnExitAnimationListener { view ->
                view.animate().alpha(0f).setDuration(240L).withEndAction { view.remove() }.start()
            }
        }
    }

    /// Fast: the screen's fastest refresh rate (90/120 Hz; left alone,
    /// Android often keeps an app at 60). Else 60 Hz (performance mode).
    /// The display mode alone isn't enough on newer Pixels: with an adaptive
    /// (LTPO) screen Android picks the rate from what the app's surfaces ask
    /// for, and Flutter's surface asks for nothing, so it sat near 60. So
    /// the surface votes for the rate too, and on Android 15+ the views ask
    /// for the "high" frame-rate category.
    private var fastRate = true
    private var fastHz = 0f

    private fun refreshRate(fast: Boolean) {
        fastRate = fast
        @Suppress("DEPRECATION")
        val screen = (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) display else windowManager.defaultDisplay)
            ?: return
        val now = screen.mode
        val modes = screen.supportedModes.filter { m ->
            m.physicalWidth == now.physicalWidth && m.physicalHeight == now.physicalHeight
        }
        val pick = if (fast) modes.maxByOrNull { it.refreshRate } else modes.minByOrNull { abs(it.refreshRate - 60f) }
        pick?.let { m ->
            fastHz = m.refreshRate
            window.attributes = window.attributes.also {
                it.preferredDisplayModeId = m.modeId
                it.preferredRefreshRate = m.refreshRate
            }
        }
        voteFrameRate()
    }

    private val votedSurfaces = java.util.WeakHashMap<SurfaceView, Boolean>()

    /// Asks every view (and Flutter's SurfaceView) for the chosen rate.
    private fun voteFrameRate() {
        val root = window?.decorView ?: return
        root.post { vote(root) }
    }

    private fun vote(v: View) {
        if (Build.VERSION.SDK_INT >= 35) {
            v.requestedFrameRate =
                if (fastRate) View.REQUESTED_FRAME_RATE_CATEGORY_HIGH else View.REQUESTED_FRAME_RATE_CATEGORY_NORMAL
        }
        if (v is SurfaceView && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            if (votedSurfaces.put(v, true) == null) {
                // (the surface is made again after the app was in the background)
                v.holder.addCallback(object : SurfaceHolder.Callback {
                    override fun surfaceCreated(holder: SurfaceHolder) = surfaceRate(holder.surface)
                    override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) =
                        surfaceRate(holder.surface)
                    override fun surfaceDestroyed(holder: SurfaceHolder) {}
                })
            }
            surfaceRate(v.holder.surface)
        }
        if (v is ViewGroup) for (i in 0 until v.childCount) vote(v.getChildAt(i))
    }

    /// Speed test: the stronger frame-rate request (see surfaceRate).
    private var strongVote = false

    /// Speed test: what the phone is doing that can hold an app back.
    /**
     * The back camera's lenses, from the logical camera CameraX opens (the
     * first back camera listed): each physical lens's 35 mm-equivalent focal
     * length. The main one is the one nearest 25 mm; a
     * telephoto is one at least 1.8x longer, and its zoom ratio is how much
     * longer. Null fields where there's none (or before Android 9).
     */
    /**
     * The phone's white balance on the latest viewfinder frame (the camera
     * plugin's DarkroomWhiteBalance): its gains, how old they are, and the
     * sensor's colour matrices and their two reference lights, from which the
     * app works out the light's colour temperature (Film Engine 2). Null if
     * the viewfinder hasn't given any.
     */
    private fun whiteBalance(): Map<String, Any?>? {
        val gains = io.flutter.plugins.camerax.DarkroomWhiteBalance.gains ?: return null
        val out = mutableMapOf<String, Any?>(
            "gains" to gains.map { it.toDouble() },
            "ageMs" to android.os.SystemClock.elapsedRealtime() - io.flutter.plugins.camerax.DarkroomWhiteBalance.at,
        )
        try {
            val cm = getSystemService(CAMERA_SERVICE) as android.hardware.camera2.CameraManager
            fun mat(t: android.hardware.camera2.params.ColorSpaceTransform?): List<Double>? =
                t?.let { m -> (0 until 9).map { m.getElement(it % 3, it / 3).toDouble() } }
            val ids = listOfNotNull(
                io.flutter.plugins.camerax.DarkroomLens.physicalId,
                io.flutter.plugins.camerax.DarkroomWhiteBalance.cameraId,
            )
            for (id in ids) {
                val c = cm.getCameraCharacteristics(id)
                val cm1 = mat(c.get(android.hardware.camera2.CameraCharacteristics.SENSOR_COLOR_TRANSFORM1)) ?: continue
                out["cm1"] = cm1
                out["cm2"] = mat(c.get(android.hardware.camera2.CameraCharacteristics.SENSOR_COLOR_TRANSFORM2))
                out["cal1"] = mat(c.get(android.hardware.camera2.CameraCharacteristics.SENSOR_CALIBRATION_TRANSFORM1))
                out["cal2"] = mat(c.get(android.hardware.camera2.CameraCharacteristics.SENSOR_CALIBRATION_TRANSFORM2))
                out["ill1"] = c.get(android.hardware.camera2.CameraCharacteristics.SENSOR_REFERENCE_ILLUMINANT1)
                out["ill2"] = c.get(android.hardware.camera2.CameraCharacteristics.SENSOR_REFERENCE_ILLUMINANT2)?.toInt()
                out["camera"] = id
                break
            }
        } catch (e: Exception) {
            out["error"] = e.toString()
        }
        return out
    }

    /** One physical lens of the back camera (teleInfo). */
    private data class PhysLens(val id: String, val focal: Float, val sensor: Double, val eq: Double)

    private fun teleInfo(): Map<String, Any?> {
        val out = mutableMapOf<String, Any?>("ratio" to null, "lenses" to "")
        try {
            val cm = getSystemService(CAMERA_SERVICE) as android.hardware.camera2.CameraManager
            fun eq(c: android.hardware.camera2.CameraCharacteristics): Double? {
                val f = c.get(android.hardware.camera2.CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)?.minOrNull() ?: return null
                val s = c.get(android.hardware.camera2.CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE) ?: return null
                val diag = Math.hypot(s.width.toDouble(), s.height.toDouble())
                return if (diag > 0) f * 43.27 / diag else null
            }
            val back = cm.cameraIdList.firstOrNull {
                cm.getCameraCharacteristics(it).get(android.hardware.camera2.CameraCharacteristics.LENS_FACING) ==
                    android.hardware.camera2.CameraCharacteristics.LENS_FACING_BACK
            } ?: return out
            val logical = cm.getCameraCharacteristics(back)
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return out
            // each physical id: its real focal length, sensor size and 35 mm
            // equivalent. A phone lists crops of a lens as more ids (same real
            // focal length, less of the sensor: a Pixel's "49 mm" and "220 mm"):
            // only the uncropped one of each focal length is a lens.
            val all = logical.physicalCameraIds.mapNotNull { id ->
                val c = cm.getCameraCharacteristics(id)
                val f = c.get(android.hardware.camera2.CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)?.minOrNull()
                val sz = c.get(android.hardware.camera2.CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)
                val e = eq(c)
                if (f == null || sz == null || e == null) null
                else PhysLens(id, f, Math.hypot(sz.width.toDouble(), sz.height.toDouble()), e)
            }
            val real = all.groupBy { Math.round(it.focal * 10) }.values.map { same -> same.maxByOrNull { it.sensor }!! }
            val byId = real.map { it.id to it.eq }
            val lenses = byId.map { it.second }
            // the main lens: the one nearest a phone main camera's ~25 mm
            val mainLens = byId.minByOrNull { abs(it.second - 25.0) }
            val main = mainLens?.second ?: eq(logical) ?: return out
            out["lenses"] = all.sortedBy { it.eq }.joinToString(", ") {
                "%s %.0f mm%s".format(it.id, it.eq, if (real.contains(it)) "" else " (crop)")
            } + " (main %.0f mm)".format(main)
            // the physical lenses' ids, for pinning one (pinLens)
            out["mainId"] = mainLens?.first
            byId.minByOrNull { it.second }?.takeIf { it.second < main * 0.75 }?.let { out["wideId"] = it.first }
            val longest = byId.maxByOrNull { it.second }
            if (longest != null && longest.second >= main * 1.8) out["teleId"] = longest.first
            val tele = lenses.maxOrNull() ?: return out
            val ratio = tele / main
            // (its zoom must be reachable on the logical camera too)
            val reach = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                logical.get(android.hardware.camera2.CameraCharacteristics.CONTROL_ZOOM_RATIO_RANGE)?.upper?.toDouble()
            } else null
            if (ratio >= 1.8 && (reach == null || reach >= ratio)) out["ratio"] = ratio
        } catch (e: Exception) {
            out["error"] = e.toString()
        }
        return out
    }

    private fun deviceState(): Map<String, Any?> {
        val power = getSystemService(POWER_SERVICE) as android.os.PowerManager
        val am = getSystemService(ACTIVITY_SERVICE) as android.app.ActivityManager
        val mem = android.app.ActivityManager.MemoryInfo().also { am.getMemoryInfo(it) }
        fun setting(name: String): Double? = try {
            Settings.System.getFloat(contentResolver, name).toDouble()
        } catch (e: Exception) {
            null
        }
        return mapOf(
            "powerSave" to power.isPowerSaveMode,
            "thermal" to (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) power.currentThermalStatus else -1),
            "peakHz" to setting("peak_refresh_rate"),
            "minHz" to setting("min_refresh_rate"),
            "freeMb" to (mem.availMem / (1024 * 1024)).toInt(),
            "lowMemory" to mem.lowMemory,
        )
    }

    /// How the phone is connected right now: Wi-Fi or mobile data, whether
    /// Android found internet on it (or a sign-in page), VPN, Private DNS,
    /// Data Saver, its own speed estimate. Nothing leaves the phone.
    private fun networkState(): Map<String, Any?> = try {
        val cm = getSystemService(CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
        val net = cm.activeNetwork
        val caps = net?.let { cm.getNetworkCapabilities(it) }
        val link = net?.let { cm.getLinkProperties(it) }
        fun has(t: Int) = caps?.hasTransport(t) == true
        fun can(c: Int) = caps?.hasCapability(c) == true
        val transport = when {
            caps == null -> "none"
            has(android.net.NetworkCapabilities.TRANSPORT_WIFI) -> "Wi-Fi"
            has(android.net.NetworkCapabilities.TRANSPORT_CELLULAR) -> "mobile data"
            has(android.net.NetworkCapabilities.TRANSPORT_ETHERNET) -> "ethernet"
            has(android.net.NetworkCapabilities.TRANSPORT_BLUETOOTH) -> "bluetooth"
            has(android.net.NetworkCapabilities.TRANSPORT_VPN) -> "VPN"
            else -> "other"
        }
        val addresses = link?.linkAddresses?.map { it.address } ?: emptyList()
        mapOf(
            "online" to (caps != null),
            "transport" to transport,
            "validated" to caps?.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_VALIDATED),
            "captive" to can(android.net.NetworkCapabilities.NET_CAPABILITY_CAPTIVE_PORTAL),
            "vpn" to has(android.net.NetworkCapabilities.TRANSPORT_VPN),
            "metered" to (caps != null && !can(android.net.NetworkCapabilities.NET_CAPABILITY_NOT_METERED)),
            "roaming" to (caps != null && Build.VERSION.SDK_INT >= 28 &&
                !can(android.net.NetworkCapabilities.NET_CAPABILITY_NOT_ROAMING)),
            "dataSaver" to (cm.restrictBackgroundStatus ==
                android.net.ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED),
            "privateDns" to (if (Build.VERSION.SDK_INT >= 28 && link?.isPrivateDnsActive == true) {
                link.privateDnsServerName ?: "automatic"
            } else {
                ""
            }),
            "downKbps" to caps?.linkDownstreamBandwidthKbps,
            "upKbps" to caps?.linkUpstreamBandwidthKbps,
            "ipv4" to addresses.any { it is java.net.Inet4Address },
            "ipv6" to addresses.any { it is java.net.Inet6Address && !it.isLinkLocalAddress },
            "airplane" to (Settings.Global.getInt(contentResolver, Settings.Global.AIRPLANE_MODE_ON, 0) != 0),
        )
    } catch (e: Exception) {
        mapOf("error" to (e.message ?: e.javaClass.simpleName))
    }

    private fun surfaceRate(surface: Surface) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || !surface.isValid) return
        val hz = if (fastRate && fastHz > 0f) fastHz else 60f
        // (speed test: "fixed source" says the content really is at this rate)
        val kind = if (strongVote) Surface.FRAME_RATE_COMPATIBILITY_FIXED_SOURCE else Surface.FRAME_RATE_COMPATIBILITY_DEFAULT
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                surface.setFrameRate(hz, kind, Surface.CHANGE_FRAME_RATE_ALWAYS)
            } else {
                surface.setFrameRate(hz, kind)
            }
        } catch (e: Exception) {
            // (a surface released in between)
        }
    }

    override fun onResume() {
        super.onResume()
        voteFrameRate()
    }

    override fun onFlutterUiDisplayed() {
        super.onFlutterUiDisplayed()
        voteFrameRate()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        cameraShortcut(intent)
    }

    /// Opened as the phone's camera from the lock screen (the secure camera
    /// shortcut): shown over the lock screen just long enough to ask for the
    /// unlock, so nobody's prints are open to whoever holds the phone. Not
    /// unlocked: closed again.
    private fun cameraShortcut(intent: Intent?) {
        if (intent?.action != MediaStore.INTENT_ACTION_STILL_IMAGE_CAMERA_SECURE) return
        val keyguard = getSystemService(KeyguardManager::class.java) ?: return
        if (!keyguard.isKeyguardLocked) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) setShowWhenLocked(true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            keyguard.requestDismissKeyguard(this, object : KeyguardManager.KeyguardDismissCallback() {
                override fun onDismissSucceeded() {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) setShowWhenLocked(false)
                }

                override fun onDismissCancelled() = finish()

                override fun onDismissError() = finish()
            })
        }
    }

    override fun onStop() {
        super.onStop()
        // A new icon picked: the launcher shows it once the app is out of
        // sight (also puts it right after a reinstall restored the pick).
        if (!isChangingConfigurations && !Looks.isShown(this)) Looks.swap(this)
    }

    override fun onDestroy() {
        rotationObserver?.let { contentResolver.unregisterContentObserver(it) }
        LateFrameGuard.install()
        super.onDestroy()
    }

    private fun autoRotate(): Boolean =
        Settings.System.getInt(contentResolver, Settings.System.ACCELEROMETER_ROTATION, 0) == 1

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val code = event.keyCode
        if (captureVolume && (code == KeyEvent.KEYCODE_VOLUME_UP || code == KeyEvent.KEYCODE_VOLUME_DOWN)) {
            val down = event.action == KeyEvent.ACTION_DOWN
            if (event.repeatCount == 0 && (down || event.action == KeyEvent.ACTION_UP)) {
                volumeChannel?.invokeMethod("key", mapOf("up" to (code == KeyEvent.KEYCODE_VOLUME_UP), "down" to down))
            }
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        val t = android.os.SystemClock.elapsedRealtime()
        super.configureFlutterEngine(flutterEngine)
        pluginsMs = android.os.SystemClock.elapsedRealtime() - t
        // darkroom/decode: captures decoded by Android's own decoder (Debug).
        CaptureDecode.register(flutterEngine.dartExecutor.binaryMessenger)
        volumeChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "darkroom/volume").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "capture" -> {
                        captureVolume = call.arguments == true
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        rotationChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "darkroom/rotation").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "autoRotate" -> result.success(autoRotate())
                    else -> result.notImplemented()
                }
            }
        }
        rotationObserver = object : ContentObserver(Handler(Looper.getMainLooper())) {
            override fun onChange(selfChange: Boolean) {
                rotationChannel?.invokeMethod("autoRotate", autoRotate())
            }
        }.also {
            contentResolver.registerContentObserver(
                Settings.System.getUriFor(Settings.System.ACCELEROMETER_ROTATION), false, it,
            )
        }
        // darkroom/display: "fast" (bool): full refresh rate, or 60 Hz in
        // performance mode.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "darkroom/display")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "fast" -> {
                        refreshRate(call.arguments == true)
                        result.success(null)
                    }
                    // the front flash: the screen at full brightness (0..1), or
                    // back to the phone's own setting (below 0)
                    "brightness" -> {
                        val v = (call.arguments as? Number)?.toFloat() ?: -1f
                        val lp = window.attributes
                        lp.screenBrightness =
                            if (v < 0f) WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE else v.coerceIn(0f, 1f)
                        window.attributes = lp
                        result.success(null)
                    }
                    // ms since Android started the app's process (Launch Timing:
                    // the time before Dart's main)
                    // the display's refresh rate right now (speed test: does
                    // something hold it at 60 while the camera runs?)
                    // (the rate apps may draw at, where Android says: on adaptive
                    // screens it can be below the display mode's)
                    "displayHz" -> {
                        @Suppress("DEPRECATION")
                        val d = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) display else windowManager.defaultDisplay
                        val render = try {
                            (d?.javaClass?.getMethod("getRenderFrameRate")?.invoke(d) as? Float)?.toDouble()
                        } catch (e: Exception) {
                            null
                        }
                        result.success(render ?: d?.refreshRate?.toDouble())
                    }
                    "deviceState" -> result.success(deviceState())
                    // Debug > Network Report and Party Roll's "Waiting on server…"
                    "network" -> result.success(networkState())
                    // a stronger 120 Hz request (true) or the usual one (false)
                    "strongVote" -> {
                        strongVote = call.arguments == true
                        voteFrameRate()
                        result.success(null)
                    }
                    // the screen kept on (true) or left to time out (false):
                    // while a speed test runs
                    "keepAwake" -> {
                        if (call.arguments == true) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(null)
                    }
                    // the phone's maker and model (speed test results)
                    "device" -> result.success("${Build.MANUFACTURER} ${Build.MODEL}")
                    // the back camera's telephoto, if it has one: the zoom at
                    // which the phone's own camera switches to it (the film
                    // lenses' TELE), and what it found (Camera Log)
                    "tele" -> result.success(teleInfo())
                    // the white balance at the shutter (Film Engine 2's light)
                    "whiteBalance" -> result.success(whiteBalance())
                    // the back camera pinned to one physical lens (null: as
                    // the phone likes); the camera opened next takes it
                    "pinLens" -> {
                        io.flutter.plugins.camerax.DarkroomLens.physicalId = call.arguments as? String
                        result.success(null)
                    }
                    // Launch Timing's breakdown of the time before Dart's main
                    "startTimes" -> result.success(
                        mapOf(
                            "activity" to activityAt,
                            "onCreate" to onCreateMs,
                            "plugins" to pluginsMs,
                            "videoLib" to videoLibMs,
                        ),
                    )
                    "sinceStart" -> result.success(
                        android.os.SystemClock.elapsedRealtime() - android.os.Process.getStartElapsedRealtime(),
                    )
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "darkroom/gestures")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Flat list of left, top, right, bottom in physical pixels;
                    // empty clears. Android 10+ only (older phones have no
                    // back gesture to fight with).
                    "exclude" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                            val v = (call.arguments as? List<*>)?.map { (it as Number).toInt() } ?: emptyList()
                            window.decorView.setSystemGestureExclusionRects(
                                v.chunked(4).filter { it.size == 4 }.map { Rect(it[0], it[1], it[2], it[3]) },
                            )
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        // darkroom/battery: the phone's charge, for the digital bodies' battery
        // gauges (and the camcorder's burned-in OSD).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "darkroom/battery")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "level" -> {
                        val bm = getSystemService(BATTERY_SERVICE) as android.os.BatteryManager
                        result.success(bm.getIntProperty(android.os.BatteryManager.BATTERY_PROPERTY_CAPACITY))
                    }
                    else -> result.notImplemented()
                }
            }
        // darkroom/device: the phone's total RAM, so the app can size its
        // work (prints developing side by side, image cache) to it.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "darkroom/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "memory" -> {
                        val am = getSystemService(ACTIVITY_SERVICE) as android.app.ActivityManager
                        val info = android.app.ActivityManager.MemoryInfo()
                        am.getMemoryInfo(info)
                        result.success(
                            mapOf("total" to info.totalMem, "lowRam" to am.isLowRamDevice, "sdk" to Build.VERSION.SDK_INT)
                        )
                    }
                    else -> result.notImplemented()
                }
            }
        // darkroom/gallery: what's still in one of our albums. Android lists the
        // app's own entries without any permission (deleted or binned ones
        // drop out).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "darkroom/gallery")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "names" -> {
                        val album = call.argument<String>("album") ?: ""
                        Thread {
                            val names = try {
                                albumNames(album)
                            } catch (e: Exception) {
                                null
                            }
                            Handler(Looper.getMainLooper()).post { result.success(names) }
                        }.start()
                    }
                    "entries" -> {
                        val album = call.argument<String>("album") ?: ""
                        Thread {
                            val list = try {
                                albumEntries(album)
                            } catch (e: Exception) {
                                null
                            }
                            Handler(Looper.getMainLooper()).post { result.success(list) }
                        }.start()
                    }
                    "rename" -> {
                        val id = call.argument<String>("id") ?: ""
                        val to = call.argument<String>("to") ?: ""
                        Thread {
                            val ok = try {
                                renameEntry(id, to)
                            } catch (e: Exception) {
                                false
                            }
                            Handler(Looper.getMainLooper()).post { result.success(ok) }
                        }.start()
                    }
                    "access" -> result.success("full")
                    "request" -> result.success(true)
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "darkroom/permissions")
            .setMethodCallHandler { call, result ->
                val perm = when (call.argument<String>("kind")) {
                    "camera" -> Manifest.permission.CAMERA
                    "microphone" -> Manifest.permission.RECORD_AUDIO
                    else -> null
                }
                when (call.method) {
                    "granted" -> result.success(perm != null && granted(perm))
                    "request" -> {
                        if (perm == null) {
                            result.success(false)
                        } else if (granted(perm)) {
                            result.success(true)
                        } else if (permissionResult != null) {
                            result.success(false)
                        } else {
                            // Answered in onRequestPermissionsResult (straight
                            // away, false, once Android has stopped asking).
                            permissionResult = result
                            requestPermissions(arrayOf(perm), PERMISSION_REQUEST)
                        }
                    }
                    // "Alarms & reminders" (Android 12+), either way round.
                    "openExactAlarms" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
                            result.success(false)
                        } else {
                            try {
                                startActivity(
                                    Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.fromParts("package", packageName, null))
                                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                )
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    "openSettings" -> {
                        try {
                            startActivity(
                                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null))
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            )
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        // darkroom/party: Party Roll's key, invite and events (PartyVault.kt).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "darkroom/party")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "get" -> {
                        val name = call.arguments as? String
                        if (!PartyVault.isName(name)) {
                            result.success(null)
                        } else {
                            PartyVault.read(this, name!!) { v -> runOnUiThread { result.success(v) } }
                        }
                    }
                    "set" -> {
                        val name = call.argument<String>("name")
                        if (!PartyVault.isName(name)) {
                            result.success(false)
                        } else {
                            PartyVault.write(this, name!!, call.argument<String>("value"))
                            result.success(true)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        // darkroom/look: the icon picked (Looks.kt), read before the first
        // frame so no rabbit is drawn with the wrong face.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "darkroom/look")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "get" -> result.success(Looks.current(this))
                    "set" -> {
                        val look = call.arguments as? String
                        if (Looks.isLook(look)) {
                            Looks.save(this, look!!)
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        // darkroom/widgets: what the home screen widget shows (DarkroomWidget.kt).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "darkroom/widgets")
            .setMethodCallHandler { call, result ->
                if (call.method != "update") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val json = call.argument<String>("json")
                if (json == null) {
                    result.success(false)
                    return@setMethodCallHandler
                }
                @Suppress("UNCHECKED_CAST")
                val images = (call.argument<Map<String, ByteArray>>("images") ?: emptyMap())
                val app = applicationContext
                Thread {
                    val ok = try {
                        DarkroomWidget.save(app, json, images)
                        true
                    } catch (e: Exception) {
                        false
                    }
                    runOnUiThread { result.success(ok) }
                }.start()
            }
        // darkroom/haptics: Darkroom's own haptic moments (DarkroomHaptics).
        val haptics = DarkroomHaptics(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "darkroom/haptics")
            .setMethodCallHandler { call, result -> haptics.handle(call, result) }
        // darkroom/crash: the crashes / freezes Android recorded for this app
        // (Android 11+), for Help > Crash Reports. Kept on the phone.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "darkroom/crash")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "exits" -> result.success(recentExits())
                    else -> result.notImplemented()
                }
            }
    }

    private fun granted(perm: String) = checkSelfPermission(perm) == PackageManager.PERMISSION_GRANTED

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != PERMISSION_REQUEST) return
        val r = permissionResult ?: return
        permissionResult = null
        r.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
    }

    /// File names in Pictures/<album> (where the gallery plugin saves images,
    /// and videos too when given an album), photos and videos; null if
    /// Android won't say.
    private fun albumNames(album: String): List<String>? {
        val dir = Environment.DIRECTORY_PICTURES + "/" + album
        val names = mutableListOf<String>()
        for (uri in listOf(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, MediaStore.Video.Media.EXTERNAL_CONTENT_URI)) {
            val (sel, args) = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                "${MediaStore.MediaColumns.RELATIVE_PATH} LIKE ?" to arrayOf("$dir%")
            } else {
                // (Android 9 and older: by path)
                "${MediaStore.MediaColumns.DATA} LIKE ?" to arrayOf("%/$dir/%")
            }
            val c = contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.DISPLAY_NAME), sel, args, null)
                ?: return null
            c.use { while (it.moveToNext()) it.getString(0)?.let(names::add) }
        }
        return names
    }

    /// The entries in Pictures/<album> with their MediaStore ids ("i:12" for
    /// images, "v:34" for videos), which survive a rename in a file manager.
    private fun albumEntries(album: String): List<Map<String, String>>? {
        val dir = Environment.DIRECTORY_PICTURES + "/" + album
        val out = mutableListOf<Map<String, String>>()
        for ((tag, uri) in listOf(
            "i" to MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
            "v" to MediaStore.Video.Media.EXTERNAL_CONTENT_URI,
        )) {
            val (sel, args) = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                "${MediaStore.MediaColumns.RELATIVE_PATH} LIKE ?" to arrayOf("$dir%")
            } else {
                "${MediaStore.MediaColumns.DATA} LIKE ?" to arrayOf("%/$dir/%")
            }
            val c = contentResolver.query(
                uri,
                arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.DISPLAY_NAME),
                sel,
                args,
                null,
            ) ?: return null
            c.use {
                while (it.moveToNext()) {
                    val name = it.getString(1) ?: continue
                    out.add(mapOf("id" to "$tag:${it.getLong(0)}", "name" to name))
                }
            }
        }
        return out
    }

    /// Renames one of the app's own photo-library entries (Android 10+; the
    /// file on disk moves with it). False if Android won't (not ours, old).
    private fun renameEntry(id: String, to: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || to.isBlank()) return false
        val parts = id.split(":")
        if (parts.size != 2) return false
        val base = if (parts[0] == "v") MediaStore.Video.Media.EXTERNAL_CONTENT_URI else MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val uri = android.content.ContentUris.withAppendedId(base, parts[1].toLongOrNull() ?: return false)
        val values = android.content.ContentValues().apply { put(MediaStore.MediaColumns.DISPLAY_NAME, to) }
        return try {
            contentResolver.update(uri, values, null, null) > 0
        } catch (e: SecurityException) {
            false
        }
    }

    /// An ANR trace cut to what tells: its head (the reason and the main
    /// thread) and the threads the main one is usually waiting on, Flutter's
    /// (raster, ui, io) and the camera's. The whole trace is far too long;
    /// cut at the front alone, the stuck thread was lost (2.2.0).
    private fun anrDigest(text: String): String {
        val head = text.take(6000)
        val names = listOf("raster", ".ui\"", ".io\"", "flutter", "camera", "imagereader", "gpu", "render")
        val threads = text.split("\n\n").filter { block ->
            val first = block.trimStart().lineSequence().firstOrNull()?.lowercase() ?: ""
            first.startsWith("\"") && names.any { first.contains(it) } && !head.contains(block.take(200))
        }
        if (threads.isEmpty()) return text.take(12000)
        return (head + "\n...\n\n" + threads.joinToString("\n\n") { it.take(2500) }).take(16000)
    }

    private fun recentExits(): List<Map<String, Any?>> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return emptyList()
        val am = getSystemService(ACTIVITY_SERVICE) as android.app.ActivityManager
        val javaCrash = CrashCatcher.last(filesDir)
        return try {
            am.getHistoricalProcessExitReasons(packageName, 0, 24).mapNotNull { e ->
                val shown = e.importance <= android.app.ActivityManager.RunningAppProcessInfo.IMPORTANCE_VISIBLE
                val reason = when (e.reason) {
                    android.app.ApplicationExitInfo.REASON_CRASH -> "Crash"
                    android.app.ApplicationExitInfo.REASON_CRASH_NATIVE -> "Native crash"
                    android.app.ApplicationExitInfo.REASON_ANR -> "Not responding"
                    android.app.ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "Failed to start"
                    android.app.ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "Killed: too much CPU or memory"
                    // (killed for memory while on screen: as bad as a crash to the person)
                    android.app.ApplicationExitInfo.REASON_LOW_MEMORY -> if (shown) "Killed: phone out of memory" else null
                    else -> null
                } ?: return@mapNotNull null
                // Android keeps no trace for a Java/Kotlin crash: ours was
                // written by CrashCatcher as the app went down. ANR traces
                // are text; native ones are binary tombstones (we keep their
                // readable strings: the library, the signal, the abort message).
                val trace = try {
                    when (e.reason) {
                        android.app.ApplicationExitInfo.REASON_CRASH ->
                            javaCrash?.takeIf { abs(it.first - e.timestamp) < 15_000 }?.second
                        android.app.ApplicationExitInfo.REASON_ANR ->
                            e.traceInputStream?.bufferedReader()?.use { anrDigest(it.readText()) }
                        else -> e.traceInputStream?.use {
                            val bytes = it.readBytes()
                            Tombstone.summary(bytes) ?: readableStrings(bytes)
                        }
                    }
                } catch (_: Exception) {
                    null
                }
                val importance = when {
                    e.importance <= android.app.ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND -> "on screen"
                    e.importance <= android.app.ActivityManager.RunningAppProcessInfo.IMPORTANCE_VISIBLE -> "visible"
                    else -> "in the background"
                }
                val details = listOfNotNull(
                    e.description?.takeIf { it.isNotBlank() },
                    "while $importance",
                    "memory ${e.pss / 1024} MB (rss ${e.rss / 1024} MB)",
                    "Android ${Build.VERSION.RELEASE}, ${Build.MANUFACTURER} ${Build.MODEL}",
                )
                mapOf(
                    "reason" to reason,
                    "description" to details.joinToString("\n"),
                    "time" to e.timestamp,
                    "pid" to e.pid,
                    "trace" to trace,
                )
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    /// The readable text in a binary tombstone (runs of 6+ printable
    /// characters), enough to see which library died and why.
    private fun readableStrings(bytes: ByteArray): String {
        val out = StringBuilder()
        val run = StringBuilder()
        for (b in bytes) {
            val c = b.toInt() and 0xFF
            if (c in 32..126) {
                run.append(c.toChar())
            } else {
                if (run.length >= 6) out.append(run).append('\n')
                run.setLength(0)
                if (out.length > 8000) break
            }
        }
        if (run.length >= 6) out.append(run)
        return out.toString().take(8000)
    }
}

/// Writes a Java/Kotlin crash's stack trace to a file as the app goes down
/// (Android's own exit record has none), for Help > Crash Reports on the
/// next launch.
private class CrashCatcher(
    private val dir: java.io.File,
    private val next: Thread.UncaughtExceptionHandler?,
) : Thread.UncaughtExceptionHandler {
    override fun uncaughtException(t: Thread, e: Throwable) {
        try {
            val trace = java.io.StringWriter().also { e.printStackTrace(java.io.PrintWriter(it)) }
            java.io.File(dir, FILE).writeText("${System.currentTimeMillis()}\nThread: ${t.name}\n$trace".take(12000))
        } catch (_: Throwable) {
        }
        next?.uncaughtException(t, e)
    }

    companion object {
        const val FILE = "last_java_crash.txt"

        fun install(dir: java.io.File) {
            val current = Thread.getDefaultUncaughtExceptionHandler()
            if (current is CrashCatcher) return
            Thread.setDefaultUncaughtExceptionHandler(CrashCatcher(dir, current))
        }

        /// (when, trace) of the last one caught, if any.
        fun last(dir: java.io.File): Pair<Long, String>? = try {
            val text = java.io.File(dir, FILE).takeIf { it.exists() }?.readText()
            text?.let {
                val nl = it.indexOf('\n')
                Pair(it.substring(0, nl).toLong(), it.substring(nl + 1))
            }
        } catch (_: Exception) {
            null
        }
    }
}

/// The engine goes as the activity does, but the camera can still hand the
/// viewfinder a frame or two on its way out: Flutter's ImageReader texture
/// then asks a detached engine for a frame and throws ("FlutterJNI is not
/// attached to native"), crashing the app as it closes (Pixel 9 Pro, 2.1.x).
/// From the first onDestroy, the main thread's loop runs inside this one,
/// which drops exactly that throw and lets every other one through.
private object LateFrameGuard {
    private var installed = false

    fun install() {
        if (installed) return
        installed = true
        Handler(Looper.getMainLooper()).post {
            while (true) {
                try {
                    Looper.loop()
                    return@post
                } catch (e: RuntimeException) {
                    if (!isLateFrame(e)) throw e
                }
            }
        }
    }

    private fun isLateFrame(e: RuntimeException): Boolean =
        e.message?.contains("FlutterJNI is not attached") == true &&
            e.stackTrace.any { it.methodName == "scheduleFrame" || it.className.contains("ImageReader") }
}

/// The parts of a native crash's tombstone (Android's protobuf, see
/// system/core/debuggerd/proto/tombstone.proto) that say what happened: the
/// signal, the abort message, the crashing thread's frames and the last log
/// lines. Read by hand (no protobuf library); null if it doesn't parse.
private object Tombstone {
    private class Reader(val b: ByteArray, var i: Int = 0, val end: Int = b.size) {
        fun more() = i < end
        fun varint(): Long {
            var r = 0L
            var shift = 0
            while (true) {
                val x = b[i++].toInt() and 0xFF
                r = r or ((x and 0x7F).toLong() shl shift)
                if ((x and 0x80) == 0) return r
                shift += 7
            }
        }
        /// (field, wire type, a reader over a length-delimited value or null)
        fun next(): Triple<Int, Int, Reader?> {
            val key = varint().toInt()
            val field = key ushr 3
            val wire = key and 7
            return when (wire) {
                0 -> { varint(); Triple(field, wire, null) }
                1 -> { i += 8; Triple(field, wire, null) }
                5 -> { i += 4; Triple(field, wire, null) }
                2 -> {
                    val len = varint().toInt()
                    val r = Reader(b, i, i + len)
                    i += len
                    Triple(field, wire, r)
                }
                else -> throw IllegalStateException("wire $wire")
            }
        }
        fun string() = String(b, i, end - i)
    }

    private fun varintField(r: Reader, want: Int): Long? {
        while (r.more()) {
            val key = r.varint().toInt()
            val field = key ushr 3
            when (key and 7) {
                0 -> { val v = r.varint(); if (field == want) return v }
                1 -> r.i += 8
                5 -> r.i += 4
                2 -> { val len = r.varint().toInt(); r.i += len }
                else -> return null
            }
        }
        return null
    }

    fun summary(bytes: ByteArray): String? = try {
        parse(bytes)
    } catch (_: Throwable) {
        null
    }

    private fun parse(bytes: ByteArray): String? {
        val top = Reader(bytes)
        val tid = varintField(Reader(bytes), 6)
        val out = StringBuilder()
        var signal = ""
        var abort = ""
        val threads = mutableMapOf<Long, Pair<String, List<String>>>()
        val logs = mutableListOf<String>()
        val causes = mutableListOf<String>()
        while (top.more()) {
            val next = top.next()
            val field = next.first
            val v = next.third ?: continue
            when (field) {
                10 -> { // Signal: name 2, code_name 4, fault address 6? (kept as text)
                    val parts = mutableListOf<String>()
                    while (v.more()) {
                        val (f, _, sv) = v.next()
                        if (sv != null && (f == 2 || f == 4)) parts += sv.string()
                    }
                    signal = parts.joinToString(" ")
                }
                14 -> abort = v.string()
                15 -> { // Cause: human_readable 1 ("null pointer dereference")
                    while (v.more()) {
                        val (cf, _, cv) = v.next()
                        if (cf == 1 && cv != null) causes += cv.string()
                    }
                }
                16 -> { // map<uint32, Thread>: key 1, value 2
                    var key = -1L
                    var name = ""
                    val frames = mutableListOf<String>()
                    while (v.more()) {
                        val key0 = v.varint().toInt()
                        val f = key0 ushr 3
                        if (f == 1 && (key0 and 7) == 0) { key = v.varint(); continue }
                        if ((key0 and 7) != 2) {
                            if ((key0 and 7) == 0) v.varint() else return null
                            continue
                        }
                        val len = v.varint().toInt()
                        val t = Reader(v.b, v.i, v.i + len)
                        v.i += len
                        if (f != 2) continue
                        while (t.more()) {
                            val (tf, _, tv) = t.next()
                            if (tv == null) continue
                            if (tf == 2) name = tv.string()
                            if (tf == 4 && frames.size < 24) {
                                var fn = ""
                                var file = ""
                                var rel = 0L
                                while (tv.more()) {
                                    val k = tv.varint().toInt()
                                    val ff = k ushr 3
                                    when (k and 7) {
                                        0 -> { val x = tv.varint(); if (ff == 1) rel = x }
                                        1 -> tv.i += 8
                                        5 -> tv.i += 4
                                        2 -> {
                                            val l = tv.varint().toInt()
                                            val str = String(tv.b, tv.i, l)
                                            tv.i += l
                                            if (ff == 4) fn = str
                                            if (ff == 6) file = str
                                        }
                                    }
                                }
                                frames += "  #%02d pc %08x  %s%s".format(
                                    frames.size, rel, file.substringAfterLast('/'),
                                    if (fn.isNotEmpty()) " ($fn)" else "",
                                )
                            }
                        }
                    }
                    if (key >= 0) threads[key] = name to frames
                }
                18 -> { // LogBuffer: name 1, logs 2 (LogMessage: tag 5, message 6, priority 4)
                    while (v.more()) {
                        val (lf, _, lv) = v.next()
                        if (lf != 2 || lv == null) continue
                        var tag = ""
                        var msg = ""
                        while (lv.more()) {
                            val (mf, _, mv) = lv.next()
                            if (mv != null && mf == 5) tag = mv.string()
                            if (mv != null && mf == 6) msg = mv.string()
                        }
                        logs += "$tag: ${msg.trim()}"
                    }
                }
            }
        }
        val crashing = tid?.let { threads[it] }
        return if (crashing == null && signal.isEmpty()) {
            null
        } else {
            out.append("Signal: ").append(signal.ifEmpty { "?" }).append('\n')
            if (causes.isNotEmpty()) out.append("Cause: ").append(causes.joinToString("; ")).append('\n')
            if (abort.isNotEmpty()) out.append("Abort: ").append(abort.take(600)).append('\n')
            if (crashing != null) {
                out.append("Thread: ").append(crashing.first).append('\n')
                crashing.second.forEach { out.append(it).append('\n') }
            }
            if (logs.isNotEmpty()) {
                out.append("\nLast log lines:\n")
                logs.takeLast(30).forEach { out.append(it.take(240)).append('\n') }
            }
            out.toString().take(9000)
        }
    }
}
