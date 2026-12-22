package com.kuhy.osm_transit_planner

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.ConnectivityManager
import android.provider.CalendarContract
import android.provider.CalendarContract.Events
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "osm_transit_planner/calendar")
            .setMethodCallHandler { call, result ->
                if (call.method == "add") result.success(addEvent(call)) else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "osm_transit_planner/network")
            .setMethodCallHandler { call, result ->
                if (call.method == "isMetered") {
                    result.success(getSystemService(ConnectivityManager::class.java).isActiveNetworkMetered)
                } else {
                    result.notImplemented()
                }
            }
    }

    /** Opens the calendar's own form, so the app needs no calendar permission. */
    private fun addEvent(call: MethodCall): Boolean {
        val intent = Intent(Intent.ACTION_INSERT, Events.CONTENT_URI)
            .putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, call.argument<Number>("start")!!.toLong())
            .putExtra(CalendarContract.EXTRA_EVENT_END_TIME, call.argument<Number>("end")!!.toLong())
            .putExtra(Events.TITLE, call.argument<String>("title"))
            .putExtra(Events.EVENT_LOCATION, call.argument<String>("location"))
            .putExtra(Events.DESCRIPTION, call.argument<String>("description"))
        return try {
            startActivity(intent)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }
}
