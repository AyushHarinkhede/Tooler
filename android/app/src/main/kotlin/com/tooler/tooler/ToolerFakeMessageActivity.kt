package com.tooler.tooler

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.text.TextUtils
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Isolated Full-Screen Simulated Message Thread opened on Lock/Home Screen
 * (when Smart delivery is enabled) or when tapping a Clone Message notification.
 * Runs in its own taskAffinity (`com.tooler.tooler.fakemsg`) and never opens Tooler.
 */
class ToolerFakeMessageActivity : Activity() {

    private var msgId = ""
    private var senderName = "Unknown"
    private var senderNumber = "+91 98765 43210"
    private var dpPath = ""
    private var messageBody = ""
    private var appLabel = "Messages"
    private var uiStyle = "google" // google | apple | samsung | tooler
    private var accentHex = "#3B82F6"
    private var timestampMs = System.currentTimeMillis()
    private val replyHistory = ArrayList<String>()

    private lateinit var rootFrame: FrameLayout
    private lateinit var messagesScroll: ScrollView
    private lateinit var messagesColumn: LinearLayout
    private lateinit var replyInput: EditText

    private var topInsetPx = 0
    private var bottomInsetPx = 0

    private val closeReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            val targetId = intent?.getStringExtra(ToolerCloneEngine.EXTRA_MSG_ID) ?: ""
            if (targetId.isEmpty() || targetId == msgId) {
                finishCleanly()
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        configureWindow()
        readExtras(intent)
        buildUi()

        val filter = IntentFilter(ToolerCloneReceiver.ACTION_CLOSE_MSG_UI)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(closeReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(closeReceiver, filter)
        }
    }

    override fun onNewIntent(intent: Intent?) {
        super.onNewIntent(intent)
        if (intent == null) return
        setIntent(intent)
        readExtras(intent)
        buildUi()
    }

    private fun configureWindow() {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                    WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isStatusBarContrastEnforced = false
            window.isNavigationBarContrastEnforced = false
        }
    }

    private fun readExtras(i: Intent) {
        msgId = i.getStringExtra(ToolerCloneEngine.EXTRA_MSG_ID) ?: ""
        senderName = (i.getStringExtra(ToolerCloneEngine.EXTRA_CALLER_NAME) ?: "Unknown").ifBlank { "Unknown" }
        senderNumber = (i.getStringExtra(ToolerCloneEngine.EXTRA_CALLER_NUMBER) ?: "+91 98765 43210").ifBlank { "+91 98765 43210" }
        dpPath = i.getStringExtra(ToolerCloneEngine.EXTRA_DP_PATH) ?: ""
        messageBody = (i.getStringExtra(ToolerCloneEngine.EXTRA_MSG_BODY) ?: "").ifBlank { "New message" }
        appLabel = (i.getStringExtra(ToolerCloneEngine.EXTRA_MSG_APP_LABEL) ?: "Messages").ifBlank { "Messages" }
        uiStyle = (i.getStringExtra(ToolerCloneEngine.EXTRA_UI_STYLE) ?: "google").lowercase(Locale.US)
        accentHex = i.getStringExtra(ToolerCloneEngine.EXTRA_ACCENT_HEX) ?: "#3B82F6"
        timestampMs = i.getLongExtra(ToolerCloneEngine.EXTRA_MSG_TIMESTAMP, System.currentTimeMillis())

        replyHistory.clear()
        val storedReply = ToolerCloneEngine.getStoredMessageReply(this, msgId)
        if (!storedReply.isNullOrBlank()) {
            replyHistory.add(storedReply)
        }
    }

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()
    private fun dpF(v: Float): Float = v * resources.displayMetrics.density

    private fun buildUi() {
        val isApple = uiStyle == "apple"
        val isSamsung = uiStyle == "samsung"
        val isTooler = uiStyle == "tooler"

        val bgColor = when {
            isApple -> Color.parseColor("#0B0C10")
            isSamsung -> Color.parseColor("#0B111A")
            isTooler -> Color.parseColor("#FFFDF7")
            else -> Color.parseColor("#111318")
        }
        val headerColor = when {
            isApple -> Color.parseColor("#161822")
            isSamsung -> Color.parseColor("#131C2A")
            isTooler -> Color.parseColor("#FFFFFF")
            else -> Color.parseColor("#1A1D24")
        }
        val textCol = if (isTooler) Color.parseColor("#181826") else Color.WHITE
        val subCol = if (isTooler) Color.parseColor("#64748B") else Color.parseColor("#94A3B8")
        val incomingBubbleCol = when {
            isApple -> Color.parseColor("#262629")
            isSamsung -> Color.parseColor("#1F2937")
            isTooler -> Color.WHITE
            else -> Color.parseColor("#242936")
        }
        val outgoingBubbleCol = when {
            isApple -> Color.parseColor("#0A84FF")
            isSamsung -> Color.parseColor("#2563EB")
            isTooler -> ToolerCloneEngine.parseColorSafe(accentHex, Color.parseColor("#6366F1"))
            else -> Color.parseColor("#1A73E8")
        }

        val ctrl = WindowCompat.getInsetsController(window, window.decorView)
        ctrl.isAppearanceLightStatusBars = isTooler
        ctrl.isAppearanceLightNavigationBars = isTooler

        rootFrame = FrameLayout(this).apply {
            setBackgroundColor(bgColor)
        }

        val mainCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }

        val topPad = maxOf(topInsetPx, dp(28))
        val botPad = maxOf(bottomInsetPx, dp(12))

        // Header Bar (Contact DP, Name, Number, Mark Read, Close)
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(headerColor)
            setPadding(dp(14), topPad + dp(10), dp(14), dp(12))
        }

        val backBtn = FrameLayout(this).apply {
            background = roundedShape(
                if (isTooler) Color.parseColor("#F1EDE2") else Color.parseColor("#24FFFFFF"),
                14
            )
            setOnClickListener { finishCleanly() }
        }
        backBtn.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.CHEVRON_RIGHT, textCol))
            rotation = 180f
        }, FrameLayout.LayoutParams(dp(20), dp(20), Gravity.CENTER))
        header.addView(backBtn, LinearLayout.LayoutParams(dp(38), dp(38)))

        val avatarBmp = ToolerCloneEngine.loadCircularAvatarBitmap(dpPath, senderName, accentHex, 128)
        val avatarView = ImageView(this).apply {
            setImageBitmap(avatarBmp)
            scaleType = ImageView.ScaleType.CENTER_CROP
        }
        header.addView(avatarView, LinearLayout.LayoutParams(dp(42), dp(42)).apply {
            leftMargin = dp(10)
        })

        val nameCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        nameCol.addView(TextView(this).apply {
            text = senderName
            textSize = 16.5f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(textCol)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        })
        nameCol.addView(TextView(this).apply {
            text = "$appLabel · $senderNumber"
            textSize = 11.5f
            setTextColor(subCol)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        })
        header.addView(nameCol, LinearLayout.LayoutParams(0, -2, 1f).apply {
            leftMargin = dp(10)
            rightMargin = dp(8)
        })

        val markReadChip = TextView(this).apply {
            text = "Mark Read"
            textSize = 11.5f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            setPadding(dp(11), dp(7), dp(11), dp(7))
            background = roundedShape(Color.parseColor("#10B981"), 14)
            setOnClickListener {
                if (msgId.isNotBlank()) {
                    ToolerCloneEngine.handleMarkMessageRead(this@ToolerFakeMessageActivity, msgId)
                }
                Toast.makeText(this@ToolerFakeMessageActivity, "Marked as read", Toast.LENGTH_SHORT).show()
                finishCleanly()
            }
        }
        header.addView(markReadChip)
        mainCol.addView(header)

        // Messages Thread Body
        messagesScroll = ScrollView(this).apply {
            isFillViewport = true
        }
        messagesColumn = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(18), dp(16), dp(16))
        }
        renderThreadBubbles(incomingBubbleCol, outgoingBubbleCol, textCol, subCol, isTooler)
        messagesScroll.addView(messagesColumn)
        mainCol.addView(messagesScroll, LinearLayout.LayoutParams(-1, 0, 1f))

        // Reply Input Composer
        val composer = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(headerColor)
            setPadding(dp(12), dp(10), dp(12), botPad + dp(8))
        }
        replyInput = EditText(this).apply {
            hint = if (isApple) "iMessage" else "Text message"
            setHintTextColor(subCol)
            setTextColor(textCol)
            textSize = 14.5f
            setPadding(dp(14), dp(10), dp(14), dp(10))
            background = roundedShape(
                if (isTooler) Color.parseColor("#F5F1E6") else Color.parseColor("#24FFFFFF"),
                22
            )
            maxLines = 4
        }
        composer.addView(replyInput, LinearLayout.LayoutParams(0, -2, 1f))

        val sendBtn = TextView(this).apply {
            text = "Send"
            textSize = 13.5f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            setPadding(dp(16), dp(10), dp(16), dp(10))
            background = roundedShape(outgoingBubbleCol, 20)
            setOnClickListener {
                val txt = replyInput.text.toString().trim()
                if (txt.isEmpty()) return@setOnClickListener
                replyInput.setText("")
                replyHistory.add(txt)
                if (msgId.isNotBlank()) {
                    ToolerCloneEngine.applyDirectReplyFromUi(
                        context = this@ToolerFakeMessageActivity,
                        msgId = msgId,
                        senderName = senderName,
                        senderNumber = senderNumber,
                        dpPath = dpPath,
                        body = messageBody,
                        appLabel = appLabel,
                        accentHex = accentHex,
                        timestampMs = timestampMs,
                        replyText = txt
                    )
                }
                renderThreadBubbles(incomingBubbleCol, outgoingBubbleCol, textCol, subCol, isTooler)
                messagesScroll.post { messagesScroll.fullScroll(View.FOCUS_DOWN) }
            }
        }
        composer.addView(sendBtn, LinearLayout.LayoutParams(-2, -2).apply { leftMargin = dp(8) })
        mainCol.addView(composer)

        rootFrame.addView(mainCol, FrameLayout.LayoutParams(-1, -1))
        setContentView(rootFrame)

        ViewCompat.setOnApplyWindowInsetsListener(rootFrame) { _, insets ->
            val sys = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.ime())
            if (sys.top != topInsetPx || sys.bottom != bottomInsetPx) {
                topInsetPx = sys.top
                bottomInsetPx = sys.bottom
                header.setPadding(dp(14), maxOf(topInsetPx, dp(28)) + dp(10), dp(14), dp(12))
                composer.setPadding(dp(12), dp(10), dp(12), maxOf(bottomInsetPx, dp(12)) + dp(8))
            }
            insets
        }
    }

    private fun renderThreadBubbles(
        incomingCol: Int,
        outgoingCol: Int,
        textCol: Int,
        subCol: Int,
        isTooler: Boolean
    ) {
        messagesColumn.removeAllViews()

        val timeFmt = SimpleDateFormat("hh:mm a", Locale.getDefault()).format(Date(timestampMs))
        messagesColumn.addView(TextView(this).apply {
            text = "Today · $timeFmt"
            textSize = 11.5f
            setTextColor(subCol)
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, dp(14))
        })

        // Incoming message bubble
        val inRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.START or Gravity.BOTTOM
        }
        val inBubble = TextView(this).apply {
            text = messageBody
            textSize = 15f
            setTextColor(textCol)
            setPadding(dp(15), dp(11), dp(15), dp(11))
            background = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                cornerRadius = dpF(20f)
                setColor(incomingCol)
                if (isTooler) setStroke(dp(1), Color.parseColor("#E2DCCF"))
            }
        }
        inRow.addView(inBubble, LinearLayout.LayoutParams(-2, -2).apply {
            rightMargin = dp(56)
        })
        messagesColumn.addView(inRow, LinearLayout.LayoutParams(-1, -2).apply {
            bottomMargin = dp(10)
        })

        // Outgoing reply bubbles
        for (reply in replyHistory) {
            val outRow = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.END
            }
            val outBubble = TextView(this).apply {
                text = reply
                textSize = 15f
                setTextColor(Color.WHITE)
                setPadding(dp(15), dp(11), dp(15), dp(11))
                background = roundedShape(outgoingCol, 20)
            }
            outRow.addView(outBubble, LinearLayout.LayoutParams(-2, -2).apply {
                leftMargin = dp(56)
            })
            messagesColumn.addView(outRow, LinearLayout.LayoutParams(-1, -2).apply {
                bottomMargin = dp(8)
            })
        }
    }

    private fun roundedShape(fillColor: Int, radiusDp: Int): GradientDrawable {
        return GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
            cornerRadius = dpF(radiusDp.toFloat())
            setColor(fillColor)
        }
    }

    private fun finishCleanly() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                finishAndRemoveTask()
            } else {
                finish()
            }
        } catch (_: Exception) {
            finish()
        }
    }

    override fun onDestroy() {
        try {
            unregisterReceiver(closeReceiver)
        } catch (_: Exception) {
        }
        super.onDestroy()
    }
}
