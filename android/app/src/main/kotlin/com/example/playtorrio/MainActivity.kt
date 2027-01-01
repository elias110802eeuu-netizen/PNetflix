package com.example.playtorrio

import java.io.File
import androidx.core.content.FileProvider
import android.content.Intent
import android.app.UiModeManager
import android.content.Context
import android.content.res.Configuration
import android.net.wifi.WifiManager
import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// AudioServiceActivity, not FlutterActivity: audio_service needs the launch
// intent routed through it so tapping the playback notification returns to
// the running app instead of starting a second copy of it.
class MainActivity : AudioServiceActivity() {
    private val CHANNEL = "com.example.playtorrio/power"
    private val BRIGHTNESS_CHANNEL = "com.pnetflix.app/brightness"
    private val UPDATE_CHANNEL = "com.pnetflix.app/update"
    private val NETWORK_CHANNEL = "com.pnetflix.app/network"
    private val SHARE_CHANNEL = "com.pnetflix.app/share"
    private val TV_MODE_CHANNEL = "com.example.playtorrio/tv_mode"
    private var wifiLock: WifiManager.WifiLock? = null
    private var wakeLock: PowerManager.WakeLock? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Android 13+ hides every notification until this is granted, and
        // nothing else in the app asked. The foreground service ran, but the
        // playback notification -- the whole point of the media session --
        // never appeared, so there was nothing to press Play or Pause on.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TV_MODE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                // The one on-device source of truth for "is this a TV" -- not a
                // width/aspect-ratio guess, which a tablet or a Chromebook in
                // landscape would also match.
                "isTv" -> {
                    val uiModeManager = applicationContext.getSystemService(Context.UI_MODE_SERVICE) as? UiModeManager
                    val byMode = uiModeManager?.currentModeType == Configuration.UI_MODE_TYPE_TELEVISION
                    // UiModeManager alone is not enough: some TV boxes report
                    // a normal UI mode while still being a leanback device
                    // with no touchscreen. The system feature flags are what
                    // a TV is declared by.
                    val pm = applicationContext.packageManager
                    val byFeature = pm.hasSystemFeature("android.software.leanback") ||
                        pm.hasSystemFeature("android.hardware.type.television")
                    result.success(byMode || byFeature)
                }
                else -> result.notImplemented()
            }
        }

        // How big the network of one of this device's addresses is, in bits,
        // for looking for televisions in all of it.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, NETWORK_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "prefixLength" -> try {
                    result.success(
                        java.net.NetworkInterface.getNetworkInterfaces().toList()
                            .flatMap { it.interfaceAddresses }
                            .firstOrNull { it.address?.hostAddress == call.arguments }
                            ?.networkPrefixLength?.toInt()
                    )
                } catch (e: Exception) {
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "text" -> try {
                    val send = Intent(Intent.ACTION_SEND)
                        .setType("text/plain")
                        .putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                    startActivity(Intent.createChooser(send, null))
                    result.success(true)
                } catch (e: Exception) {
                    result.success(false)
                }
                else -> result.notImplemented()
            }
        }

        // Opens the installer on an update that is already downloaded. The
        // updater plugin only does so right after downloading, and Android
        // ignores it when the app is not in front at that moment.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATE_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "install" -> {
                    val folder = File(applicationInfo.dataDir, "files/ota_update").canonicalFile
                    val file = File(folder, "${call.arguments}").canonicalFile
                    if (file.parentFile != folder || !file.exists()) {
                        result.success(false)
                    } else {
                        try {
                            val uri = FileProvider.getUriForFile(this, "$packageName.ota_update_provider", file)
                            startActivity(
                                Intent(Intent.ACTION_VIEW)
                                    .setDataAndType(uri, "application/vnd.android.package-archive")
                                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            )
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }

        // The player's brightness gesture. It sets this window only, so the
        // rest of the phone never changes.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BRIGHTNESS_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "get" -> {
                    val own = window.attributes.screenBrightness
                    val system = Settings.System.getInt(
                        contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128
                    ) / 255.0
                    result.success(if (own >= 0) own.toDouble() else system.coerceIn(0.0, 1.0))
                }
                "set" -> {
                    val value = (call.arguments as? Double)?.toFloat()
                    if (value != null) {
                        window.attributes = window.attributes.apply { screenBrightness = value }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "acquireLocks" -> {
                    try {
                        // 1. High-Performance Low-Latency Wi-Fi Lock
                        if (wifiLock == null) {
                            val wifiManager = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                            // The low latency one rests while the screen is off,
                            // which is when this is needed. From 14 on there is
                            // no other.
                            val lockMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                                WifiManager.WIFI_MODE_FULL_LOW_LATENCY
                            } else {
                                WifiManager.WIFI_MODE_FULL_HIGH_PERF
                            }
                            wifiLock = wifiManager?.createWifiLock(lockMode, "playtorrio:stream_wifi")?.apply {
                                setReferenceCounted(false)
                            }
                        }
                        if (wifiLock?.isHeld == false) {
                            wifiLock?.acquire()
                        }

                        // 2. Partial Wake Lock (prevents CPU sleep during streaming)
                        if (wakeLock == null) {
                            val powerManager = applicationContext.getSystemService(Context.POWER_SERVICE) as? PowerManager
                            wakeLock = powerManager?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "playtorrio:stream_wake")?.apply {
                                setReferenceCounted(false)
                            }
                        }
                        if (wakeLock?.isHeld == false) {
                            wakeLock?.acquire(3 * 60 * 60 * 1000L) // 3 hours timeout safety
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("LOCK_ERROR", e.message, null)
                    }
                }
                "releaseLocks" -> {
                    try {
                        if (wifiLock?.isHeld == true) {
                            wifiLock?.release()
                        }
                        if (wakeLock?.isHeld == true) {
                            wakeLock?.release()
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("LOCK_ERROR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        try {
            if (wifiLock?.isHeld == true) wifiLock?.release()
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Exception) {}
        super.onDestroy()
    }
}