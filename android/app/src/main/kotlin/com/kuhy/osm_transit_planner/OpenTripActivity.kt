package com.kuhy.osm_transit_planner

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/**
 * Takes the link of a trip from another app and gives it to [MainActivity]. Android would open
 * that one a second time inside the other app; from here the one that is already open is asked
 * for.
 */
class OpenTripActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        startActivity(
            Intent(this, MainActivity::class.java)
                .putExtra(TRIP, intent.dataString)
                .addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP,
                ),
        )
        finish()
    }

    companion object {
        /** The link, as `trip_map` of `~/src/utils` writes it. */
        const val TRIP = "trip"
    }
}
