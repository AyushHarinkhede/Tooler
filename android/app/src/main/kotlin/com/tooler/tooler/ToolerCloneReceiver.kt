package com.tooler.tooler

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.PowerManager
import org.json.JSONObject

/**
 * Receives scheduled Clone Fake Call triggers, Fake Message delivery triggers,
 * notification actions (Decline Call, Mark as Read, Inline Direct Reply),
 * and device Boot / Time change recovery & rescheduling.
 */
class ToolerCloneReceiver : BroadcastReceiver() {

    companion object {
        const val ACTION_CLONE_CALL_TRIGGER = "com.tooler.tooler.ACTION_CLONE_CALL_TRIGGER"
        const val ACTION_CLONE_MESSAGE_TRIGGER = "com.tooler.tooler.ACTION_CLONE_MESSAGE_TRIGGER"
        const val ACTION_CLONE_CALL_DECLINE = "com.tooler.tooler.ACTION_CLONE_CALL_DECLINE"
        const val ACTION_CLONE_MSG_MARK_READ = "com.tooler.tooler.ACTION_CLONE_MSG_MARK_READ"
        const val ACTION_CLONE_MSG_REPLY = "com.tooler.tooler.ACTION_CLONE_MSG_REPLY"
        const val ACTION_CLOSE_CALL_UI = "com.tooler.tooler.ACTION_CLOSE_CLONE_CALL_UI"
        const val ACTION_CLOSE_MSG_UI = "com.tooler.tooler.ACTION_CLOSE_CLONE_MSG_UI"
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
                    ToolerCloneEngine.dispatchDueAndReschedule(appCtx)
                } catch (_: Throwable) {
                } finally {
                    try {
                        pending.finish()
                    } catch (_: Throwable) {
                    }
                }
            }

            ACTION_CLONE_CALL_TRIGGER -> {
                try {
                    val pm = appCtx.getSystemService(Context.POWER_SERVICE) as? PowerManager
                    val wl = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Tooler:CloneCallWake")
                    wl?.acquire(15_000L)
                } catch (_: Throwable) {
                }

                val callId = intent.getStringExtra(ToolerCloneEngine.EXTRA_CALL_ID) ?: ""
                val obj = JSONObject().apply {
                    put("id", callId)
                    put("callerName", intent.getStringExtra(ToolerCloneEngine.EXTRA_CALLER_NAME) ?: "Unknown")
                    put("callerNumber", intent.getStringExtra(ToolerCloneEngine.EXTRA_CALLER_NUMBER) ?: "+91 98765 43210")
                    put("callerSubtitle", intent.getStringExtra(ToolerCloneEngine.EXTRA_CALLER_SUBTITLE) ?: "Mobile")
                    put("dpPath", intent.getStringExtra(ToolerCloneEngine.EXTRA_DP_PATH) ?: "")
                    put("bgPath", intent.getStringExtra(ToolerCloneEngine.EXTRA_BG_PATH) ?: "")
                    put("uiStyle", intent.getStringExtra(ToolerCloneEngine.EXTRA_UI_STYLE) ?: "google")
                    put("deliveryMode", intent.getStringExtra(ToolerCloneEngine.EXTRA_DELIVERY_MODE) ?: "smart")
                    put("ringtoneKey", intent.getStringExtra(ToolerCloneEngine.EXTRA_RINGTONE_KEY) ?: "system_ringtone")
                    put("customRingtonePath", intent.getStringExtra(ToolerCloneEngine.EXTRA_CUSTOM_RINGTONE) ?: "")
                    put("sound", intent.getBooleanExtra(ToolerCloneEngine.EXTRA_SOUND, true))
                    put("vibrate", intent.getBooleanExtra(ToolerCloneEngine.EXTRA_VIBRATE, true))
                    put("accentHex", intent.getStringExtra(ToolerCloneEngine.EXTRA_ACCENT_HEX) ?: "#A855F7")
                    put("themeMode", intent.getStringExtra(ToolerCloneEngine.EXTRA_THEME_MODE) ?: "auto")
                    put("appIsDark", intent.getBooleanExtra(ToolerCloneEngine.EXTRA_APP_IS_DARK, false))
                    put("isPreview", intent.getBooleanExtra(ToolerCloneEngine.EXTRA_IS_PREVIEW, false))
                }
                ToolerCloneEngine.recordStatusUpdate(appCtx, "call", callId, "triggered")
                ToolerCloneEngine.startIncomingCallService(appCtx, obj)
            }

            ACTION_CLONE_MESSAGE_TRIGGER -> {
                try {
                    val pm = appCtx.getSystemService(Context.POWER_SERVICE) as? PowerManager
                    val wl = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Tooler:CloneMsgReceiverWake")
                    wl?.acquire(10_000L)
                } catch (_: Throwable) {
                }

                val msgId = intent.getStringExtra(ToolerCloneEngine.EXTRA_MSG_ID)
                    ?: "msg_${System.currentTimeMillis()}"
                val senderName = intent.getStringExtra(ToolerCloneEngine.EXTRA_CALLER_NAME) ?: "Unknown"
                val senderNumber = intent.getStringExtra(ToolerCloneEngine.EXTRA_CALLER_NUMBER) ?: ""
                val dpPath = intent.getStringExtra(ToolerCloneEngine.EXTRA_DP_PATH) ?: ""
                val body = intent.getStringExtra(ToolerCloneEngine.EXTRA_MSG_BODY) ?: ""
                val appLabel = intent.getStringExtra(ToolerCloneEngine.EXTRA_MSG_APP_LABEL) ?: "Messages"
                val uiStyle = intent.getStringExtra(ToolerCloneEngine.EXTRA_UI_STYLE) ?: "google"
                val deliveryMode = intent.getStringExtra(ToolerCloneEngine.EXTRA_DELIVERY_MODE) ?: "smart"
                val sound = intent.getBooleanExtra(ToolerCloneEngine.EXTRA_SOUND, true)
                val vibrate = intent.getBooleanExtra(ToolerCloneEngine.EXTRA_VIBRATE, true)
                val accentHex = intent.getStringExtra(ToolerCloneEngine.EXTRA_ACCENT_HEX) ?: "#3B82F6"
                val themeMode = intent.getStringExtra(ToolerCloneEngine.EXTRA_THEME_MODE) ?: "auto"
                val appIsDark = intent.getBooleanExtra(ToolerCloneEngine.EXTRA_APP_IS_DARK, false)
                val ts = intent.getLongExtra(ToolerCloneEngine.EXTRA_MSG_TIMESTAMP, System.currentTimeMillis())

                ToolerCloneEngine.deliverFakeMessage(
                    context = appCtx,
                    msgId = msgId,
                    senderName = senderName,
                    senderNumber = senderNumber,
                    dpPath = dpPath,
                    body = body,
                    appLabel = appLabel,
                    uiStyle = uiStyle,
                    deliveryMode = deliveryMode,
                    sound = sound,
                    vibrate = vibrate,
                    accentHex = accentHex,
                    timestampMs = ts,
                    themeMode = themeMode,
                    appIsDark = appIsDark
                )
            }

            ACTION_CLONE_CALL_DECLINE -> {
                val callId = intent.getStringExtra(ToolerCloneEngine.EXTRA_CALL_ID) ?: ""
                ToolerCloneEngine.recordStatusUpdate(appCtx, "call", callId, "declined")
                ToolerFakeCallService.stopIfRunning(appCtx)
                appCtx.sendBroadcast(Intent(ACTION_CLOSE_CALL_UI).setPackage(appCtx.packageName))
            }

            ACTION_CLONE_MSG_MARK_READ -> {
                val msgId = intent.getStringExtra(ToolerCloneEngine.EXTRA_MSG_ID) ?: ""
                if (msgId.isNotBlank()) {
                    ToolerCloneEngine.handleMarkMessageRead(appCtx, msgId)
                }
            }

            ACTION_CLONE_MSG_REPLY -> {
                ToolerCloneEngine.handleInlineMessageReply(appCtx, intent)
            }
        }
    }
}
