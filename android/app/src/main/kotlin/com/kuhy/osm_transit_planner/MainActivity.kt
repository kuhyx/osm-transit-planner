package com.kuhy.osm_transit_planner

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var askedToNotify = false

    /** The link of a trip that another app opened, until the screens take it. */
    private var trip: String? = null
    private var trips: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // An app that comes back, or is opened from the list of recent ones, gets its old
        // intent again: that trip was already shown.
        val again = savedInstanceState != null ||
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (!again) trip = intent.getStringExtra(OpenTripActivity.TRIP)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        trip = intent.getStringExtra(OpenTripActivity.TRIP) ?: return
        trips?.invokeMethod("arrived", null)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        trips = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "osm_transit_planner/trip")
            .apply {
                setMethodCallHandler { call, result ->
                    if (call.method == "take") {
                        result.success(trip)
                        trip = null
                    } else {
                        result.notImplemented()
                    }
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "osm_transit_planner/share")
            .setMethodCallHandler { call, result ->
                if (call.method == "send") {
                    share(call)
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "osm_transit_planner/network")
            .setMethodCallHandler { call, result ->
                if (call.method == "isMetered") {
                    result.success(isMetered())
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "osm_transit_planner/calendar")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "fix" -> result.success(calendarFix())
                    "store" -> {
                        appStore()?.let(::startActivity)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "osm_transit_planner/downloads")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "show" -> {
                        showDownload(call)
                        result.success(null)
                    }
                    "hide" -> {
                        DownloadService.hide()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun appStore(): Intent? = packageManager.getLaunchIntentForPackage("com.kuhy.app_store")

    /**
     * What the calendar app needs when it did not take the events: installed already, it is too
     * old. Null without the app store, where both are done.
     */
    private fun calendarFix(): String? {
        if (appStore() == null) return null
        return try {
            packageManager.getPackageInfo("com.kuhy.google_calendar_client", 0)
            "update"
        } catch (_: PackageManager.NameNotFoundException) {
            "install"
        }
    }

    // The download ends with the app.
    override fun onDestroy() {
        DownloadService.hide()
        super.onDestroy()
    }

    private fun showDownload(call: MethodCall) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !askedToNotify) {
            askedToNotify = true
            val notify = Manifest.permission.POST_NOTIFICATIONS
            if (checkSelfPermission(notify) != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(arrayOf(notify), 0)
            }
        }
        DownloadService.show(
            this,
            call.argument<String>("title")!!,
            call.argument<String>("text")!!,
            call.argument<Int>("percent")!!,
        )
    }

    /**
     * Whether the connection costs money. Android calls every VPN metered that does not say
     * otherwise, so with a VPN over Wi-Fi the Wi-Fi itself decides.
     */
    private fun isMetered(): Boolean {
        val manager = getSystemService(ConnectivityManager::class.java)
        if (!manager.isActiveNetworkMetered) return false
        val active = manager.getNetworkCapabilities(manager.activeNetwork) ?: return true
        if (!active.hasTransport(NetworkCapabilities.TRANSPORT_VPN) ||
            !active.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
            active.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)
        ) {
            return true
        }
        @Suppress("DEPRECATION") // The replacement is a callback, too much for one question.
        return manager.allNetworks.mapNotNull(manager::getNetworkCapabilities).none {
            !it.hasTransport(NetworkCapabilities.TRANSPORT_VPN) &&
                it.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) &&
                it.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                it.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
        }
    }

    /** Opens Android's list of apps that can send a text. */
    private fun share(call: MethodCall) {
        val send = Intent(Intent.ACTION_SEND)
            .setType("text/plain")
            .putExtra(Intent.EXTRA_TITLE, call.argument<String>("title"))
            .putExtra(Intent.EXTRA_TEXT, call.argument<String>("text"))
        startActivity(Intent.createChooser(send, null))
    }
}
