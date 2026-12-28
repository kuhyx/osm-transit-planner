package com.kuhy.osm_transit_planner

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder

/**
 * Says how far a download is, and keeps Android from freezing the app before it is done.
 * The download itself is in Dart (lib/core/offline/downloads.dart).
 */
class DownloadService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        running = this
        // Android ends an app whose service stops without having shown this.
        // `show` makes the notification before it starts the service.
        startForeground(NOTICE, latest!!, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        if (!wanted) stopSelf()
        return START_NOT_STICKY
    }

    /** Android allows six hours a day; the app goes on when it is opened again. */
    override fun onTimeout(startId: Int, fgsType: Int) = hide()

    override fun onTaskRemoved(rootIntent: Intent?) = hide()

    // Whether it is wanted stays: the next download may have asked for a new one already.
    override fun onDestroy() {
        running = null
    }

    companion object {
        private const val CHANNEL = "downloads"
        private const val NOTICE = 1

        private var running: DownloadService? = null
        private var latest: Notification? = null

        /** Whether it should run: it may have been asked to start, and not be there yet. */
        private var wanted = false

        fun show(context: Context, title: String, text: String, percent: Int) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
            val manager = context.getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Offline", NotificationManager.IMPORTANCE_LOW),
            )
            val open = Intent(context, MainActivity::class.java)
            latest = Notification.Builder(context, CHANNEL)
                .setSmallIcon(android.R.drawable.stat_sys_download)
                .setContentTitle(title)
                .setContentText(text)
                .setProgress(100, percent, percent == 0)
                .setOnlyAlertOnce(true)
                .setOngoing(true)
                .setContentIntent(
                    PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE),
                )
                .build()
            if (wanted) {
                if (running != null) manager.notify(NOTICE, latest)
                return
            }
            wanted = true
            try {
                context.startForegroundService(Intent(context, DownloadService::class.java))
            } catch (_: IllegalStateException) {
                // Only an app on the screen may start it.
                wanted = false
            }
        }

        fun hide() {
            wanted = false
            running?.stopSelf()
        }
    }
}
