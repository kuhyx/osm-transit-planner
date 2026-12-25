package com.kuhy.osm_transit_planner

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.provider.CalendarContract
import android.provider.CalendarContract.Events
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var askedToNotify = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "osm_transit_planner/calendar")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "add" -> result.success(addEvent(call))
                    "addAll" -> result.success(addEvents(call.arguments as String))
                    else -> result.notImplemented()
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

    /**
     * Opens the calendar's own form, so the app needs no calendar permission: that of kuhy's
     * calendar app, or of any other where that one is missing.
     */
    private fun addEvent(call: MethodCall): Boolean {
        val intent = Intent(Intent.ACTION_INSERT, Events.CONTENT_URI)
            .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, call.argument<Number>("start")!!.toLong())
            .putExtra(CalendarContract.EXTRA_EVENT_END_TIME, call.argument<Number>("end")!!.toLong())
            .putExtra(Events.TITLE, call.argument<String>("title"))
            .putExtra(Events.EVENT_LOCATION, call.argument<String>("location"))
            .putExtra(Events.DESCRIPTION, call.argument<String>("description"))
        return open(Intent(intent).setPackage(CALENDAR)) || open(intent)
    }

    /** Android knows no way to add several events at once; kuhy's calendar app has its own. */
    private fun addEvents(events: String): Boolean =
        open(Intent("$CALENDAR.ADD_EVENTS").setPackage(CALENDAR).putExtra("events", events))

    private fun open(intent: Intent): Boolean = try {
        startActivity(intent)
        true
    } catch (_: ActivityNotFoundException) {
        false
    }

    /** Opens Android's list of apps that can send a text. */
    private fun share(call: MethodCall) {
        val send = Intent(Intent.ACTION_SEND)
            .setType("text/plain")
            .putExtra(Intent.EXTRA_TITLE, call.argument<String>("title"))
            .putExtra(Intent.EXTRA_TEXT, call.argument<String>("text"))
        startActivity(Intent.createChooser(send, null))
    }

    private companion object {
        const val CALENDAR = "com.kuhy.google_calendar_client"
    }
}
