package com.tooler.tooler

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import androidx.core.content.ContextCompat

/**
 * Receives exact AlarmManager.setAlarmClock triggers for Alarms, Snoozes & Timers,
 * notification action buttons (Dismiss / Snooze / +1 Min), and device Boot/Time events.
 * Works reliably even when Tooler has been killed from RAM.
 */
class ToolerAlertReceiver : BroadcastReceiver() {

    companion object {
        const val ACTION_ALARM_TRIGGER = "com.tooler.tooler.ACTION_ALARM_TRIGGER"
        const val ACTION_TIMER_TRIGGER = "com.tooler.tooler.ACTION_TIMER_TRIGGER"
        const val ACTION_DISMISS = "com.tooler.tooler.ACTION_DISMISS_ALERT"
        const val ACTION_SNOOZE = "com.tooler.tooler.ACTION_SNOOZE_ALERT"
        const val ACTION_TIMER_PLUS_ONE = "com.tooler.tooler.ACTION_TIMER_PLUS_ONE"
        const val ACTION_CLOSE_ALERT_UI = "com.tooler.tooler.ACTION_CLOSE_ALERT_UI"
    }

    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) return
        val appCtx = context.applicationContext
        val action = intent.action ?: return

        when (action) {
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            "android.intent.action.QUICKBOOT_POWERON",
            "com.htc.intent.action.QUICKBOOT_POWERON" -> {
                val pending = goAsync()
                try {
                    ToolerAlertEngine.rescheduleAllFromDisk(appCtx)
                } catch (_: Throwable) {
                } finally {
                    try { pending.finish() } catch (_: Throwable) {}
                }
            }

            ACTION_ALARM_TRIGGER,
            ACTION_TIMER_TRIGGER -> {
                // Keep CPU awake until foreground service starts
                try {
                    val pm = appCtx.getSystemService(Context.POWER_SERVICE) as? PowerManager
                    val wl = pm?.newWakeLock(
                        PowerManager.PARTIAL_WAKE_LOCK,
                        "Tooler:AlertReceiverWake"
                    )
                    wl?.acquire(15_000L)
                } catch (_: Throwable) {
                }

                val alertType = intent.getStringExtra(ToolerAlertService.EXTRA_ALERT_TYPE)
                    ?: if (action == ACTION_TIMER_TRIGGER) "timer" else "alarm"
                val alertId = intent.getStringExtra(ToolerAlertService.EXTRA_ALERT_ID) ?: "alert"
                val isRepeat = intent.getBooleanExtra(ToolerAlertService.EXTRA_IS_REPEAT, false)

                if (alertType == "alarm" && isRepeat) {
                    ToolerAlertEngine.rescheduleNextOccurrenceIfRepeat(appCtx, alertId)
                }

                val svcIntent = Intent(appCtx, ToolerAlertService::class.java).apply {
                    putExtras(intent)
                    putExtra(ToolerAlertService.EXTRA_ALERT_TYPE, alertType)
                    putExtra(ToolerAlertService.EXTRA_ALERT_ID, alertId)
                }
                try {
                    ContextCompat.startForegroundService(appCtx, svcIntent)
                } catch (_: Throwable) {
                }
            }

            ACTION_DISMISS -> {
                val alertType = intent.getStringExtra(ToolerAlertService.EXTRA_ALERT_TYPE) ?: "alarm"
                val alertId = intent.getStringExtra(ToolerAlertService.EXTRA_ALERT_ID) ?: ""
                val isRepeat = intent.getBooleanExtra(ToolerAlertService.EXTRA_IS_REPEAT, false)
                ToolerAlertEngine.handleNativeDismiss(appCtx, alertType, alertId, isRepeat)
                ToolerAlertService.stopIfRunning(appCtx)
                appCtx.sendBroadcast(Intent(ACTION_CLOSE_ALERT_UI).setPackage(appCtx.packageName))
            }

            ACTION_SNOOZE -> {
                val alertId = intent.getStringExtra(ToolerAlertService.EXTRA_ALERT_ID) ?: "snooze"
                val label = intent.getStringExtra(ToolerAlertService.EXTRA_LABEL) ?: "Alarm"
                val snoozeMins = intent.getIntExtra(ToolerAlertService.EXTRA_SNOOZE_MINS, 5)
                val sound = intent.getBooleanExtra(ToolerAlertService.EXTRA_SOUND, true)
                val vibrate = intent.getBooleanExtra(ToolerAlertService.EXTRA_VIBRATE, true)
                val soundKey = intent.getStringExtra(ToolerAlertService.EXTRA_SOUND_KEY) ?: "alarm"
                val customPath = intent.getStringExtra(ToolerAlertService.EXTRA_CUSTOM_PATH) ?: ""
                val mission = intent.getStringExtra(ToolerAlertService.EXTRA_MISSION) ?: "math"
                val mathDiff = intent.getIntExtra(ToolerAlertService.EXTRA_MATH_DIFF, 1)
                val shakeTarget = intent.getIntExtra(ToolerAlertService.EXTRA_SHAKE_TARGET, 20)
                val isRepeat = intent.getBooleanExtra(ToolerAlertService.EXTRA_IS_REPEAT, false)

                ToolerAlertEngine.handleNativeSnooze(
                    context = appCtx,
                    alertId = alertId,
                    label = label,
                    snoozeMinutes = snoozeMins,
                    sound = sound,
                    vibrate = vibrate,
                    soundKey = soundKey,
                    customSoundPath = customPath,
                    mission = mission,
                    mathDifficulty = mathDiff,
                    shakeTarget = shakeTarget,
                    isRepeat = isRepeat
                )
                ToolerAlertService.stopIfRunning(appCtx)
                appCtx.sendBroadcast(Intent(ACTION_CLOSE_ALERT_UI).setPackage(appCtx.packageName))
            }

            ACTION_TIMER_PLUS_ONE -> {
                val label = intent.getStringExtra(ToolerAlertService.EXTRA_LABEL) ?: "01:00"
                val sound = intent.getBooleanExtra(ToolerAlertService.EXTRA_SOUND, true)
                val vibrate = intent.getBooleanExtra(ToolerAlertService.EXTRA_VIBRATE, true)
                ToolerAlertEngine.handleNativeTimerPlusOneMinute(appCtx, label, sound, vibrate)
                ToolerAlertService.stopIfRunning(appCtx)
                appCtx.sendBroadcast(Intent(ACTION_CLOSE_ALERT_UI).setPackage(appCtx.packageName))
            }
        }
    }
}
