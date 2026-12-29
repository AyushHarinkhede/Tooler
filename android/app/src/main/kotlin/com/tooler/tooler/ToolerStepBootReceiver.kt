package com.tooler.tooler

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build

/**
 * Boot & Package Replaced Receiver for Tooler 24/7 Hardware Step Tracking.
 * Re-schedules the Doze-safe JobScheduler sync and flushes the hardware step
 * hub after reboot/update. On Android < 14, also restarts the continuous
 * foreground health service directly (Android 14+ restricts FGS launches from
 * BOOT_COMPLETED, so it relies on the hardware co-processor + JobScheduler
 * until the next app open).
 */
class ToolerStepBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) return

        val action = intent.action
        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED ||
            action == "android.intent.action.QUICKBOOT_POWERON" ||
            action == "com.htc.intent.action.QUICKBOOT_POWERON"
        ) {
            try {
                if (ToolerStepService.hasActivityPermission(context)) {
                    ToolerStepSyncJobService.schedule(context)
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                        ToolerStepService.startBackgroundTrackingSafely(context, uiActive = false)
                    }
                    val pendingResult = goAsync()
                    ToolerStepService.syncHardwareSnapshotOnce(context) {
                        try { pendingResult.finish() } catch (_: Throwable) {}
                    }
                }
            } catch (_: Throwable) {}
        }
    }
}
