package com.tooler.tooler

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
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
 * Isolated Full-Screen Simulated Message Thread supporting:
 * - "google"  : Google Messages Material 3 (RCS header, Call/Video icons, RCS composer)
 * - "apple"   : Apple iMessage (Centered avatar header, FaceTime icon, tailed bubbles, iMessage capsule)
 * - "samsung" : Samsung One UI Messages
 * - "tooler"  : Tooler Stationery Notebook Signature Messages
 * All 4 themes adapt cleanly to Light and Dark theme modes (`auto` | `light` | `dark`).
 */
class ToolerFakeMessageActivity : Activity() {

    private var msgId = ""
    private var senderName = "Unknown"
    private var senderNumber = "+91 98765 43210"
    private var dpPath = ""
    private var messageBody = ""
    private var appLabel = "Messages"
    private var uiStyle = "google" // google | apple | samsung | tooler
    private var themeMode = "auto" // auto | light | dark
    private var appIsDark = false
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
        ToolerAppShield.applyToActivity(this)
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
        themeMode = (i.getStringExtra(ToolerCloneEngine.EXTRA_THEME_MODE) ?: "auto").lowercase(Locale.US)
        appIsDark = i.getBooleanExtra(ToolerCloneEngine.EXTRA_APP_IS_DARK, false)
        accentHex = i.getStringExtra(ToolerCloneEngine.EXTRA_ACCENT_HEX) ?: "#3B82F6"
        timestampMs = i.getLongExtra(ToolerCloneEngine.EXTRA_MSG_TIMESTAMP, System.currentTimeMillis())

        replyHistory.clear()
        val storedReply = ToolerCloneEngine.getStoredMessageReply(this, msgId)
        if (!storedReply.isNullOrBlank()) {
            replyHistory.add(storedReply)
        }
    }

    private fun isLightSurface(): Boolean {
        return when (themeMode) {
            "light" -> true
            "dark" -> false
            else -> {
                if (intent?.hasExtra(ToolerCloneEngine.EXTRA_APP_IS_DARK) == true) {
                    !appIsDark
                } else {
                    try {
                        val sp = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                        val mode = sp.getString("flutter.theme_mode", "") ?: ""
                        if (mode == "blueprintChalkboard") false
                        else if (mode == "classicDoodle") true
                        else (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) != Configuration.UI_MODE_NIGHT_YES
                    } catch (_: Exception) {
                        true
                    }
                }
            }
        }
    }

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()
    private fun dpF(v: Float): Float = v * resources.displayMetrics.density

    private fun triggerFakeCallFromThread() {
        ToolerCloneEngine.triggerFakeCallNow(
            this,
            mapOf(
                "id" to "msg_call_${System.currentTimeMillis()}",
                "callerName" to senderName,
                "callerNumber" to senderNumber,
                "callerSubtitle" to "Mobile",
                "dpPath" to dpPath,
                "uiStyle" to uiStyle,
                "themeMode" to themeMode,
                "appIsDark" to !isLightSurface(),
                "accentHex" to accentHex,
                "isPreview" to true
            )
        )
    }

    private fun buildUi() {
        val isApple = uiStyle == "apple"
        val isSamsung = uiStyle == "samsung"
        val isTooler = uiStyle == "tooler"
        val isLight = isLightSurface()

        val bgColor = when {
            isApple -> if (isLight) Color.WHITE else Color.parseColor("#000000")
            isSamsung -> if (isLight) Color.parseColor("#F5F7FA") else Color.parseColor("#0B111A")
            isTooler -> if (isLight) Color.parseColor("#FFFDF7") else Color.parseColor("#11131C")
            else -> if (isLight) Color.parseColor("#FFFFFF") else Color.parseColor("#121318")
        }
        val headerColor = when {
            isApple -> if (isLight) Color.parseColor("#F8F8FA") else Color.parseColor("#16161A")
            isSamsung -> if (isLight) Color.parseColor("#FFFFFF") else Color.parseColor("#131C2A")
            isTooler -> if (isLight) Color.parseColor("#FFFFFF") else Color.parseColor("#1B1E2C")
            else -> if (isLight) Color.parseColor("#F4F6FC") else Color.parseColor("#1A1C23")
        }
        val textCol = if (isLight) Color.parseColor("#111827") else Color.WHITE
        val subCol = if (isLight) Color.parseColor("#6B7280") else Color.parseColor("#9CA3AF")
        val incomingBubbleCol = when {
            isApple -> if (isLight) Color.parseColor("#E9E9EB") else Color.parseColor("#262629")
            isSamsung -> if (isLight) Color.parseColor("#EAEFF5") else Color.parseColor("#1F2937")
            isTooler -> if (isLight) Color.WHITE else Color.parseColor("#1F2333")
            else -> if (isLight) Color.parseColor("#EFF3F8") else Color.parseColor("#272A33")
        }
        val outgoingBubbleCol = when {
            isApple -> if (isLight) Color.parseColor("#007AFF") else Color.parseColor("#0A84FF")
            isSamsung -> Color.parseColor("#2563EB")
            isTooler -> ToolerCloneEngine.parseColorSafe(accentHex, Color.parseColor("#6366F1"))
            else -> Color.parseColor("#0B57D0")
        }

        val ctrl = WindowCompat.getInsetsController(window, window.decorView)
        ctrl.isAppearanceLightStatusBars = isLight
        ctrl.isAppearanceLightNavigationBars = isLight

        rootFrame = FrameLayout(this).apply {
            setBackgroundColor(bgColor)
        }

        val mainCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }

        val topPad = maxOf(topInsetPx, dp(28))
        val botPad = maxOf(bottomInsetPx, dp(12))

        // Style-Authentic Header Bar
        val header: View = if (isApple) {
            buildAppleMessageHeader(headerColor, textCol, subCol, isLight, topPad)
        } else {
            buildGoogleSamsungToolerHeader(headerColor, textCol, subCol, isLight, isTooler, topPad)
        }
        mainCol.addView(header)

        // Subtle divider below header
        mainCol.addView(View(this).apply {
            setBackgroundColor(if (isLight) Color.parseColor("#14000000") else Color.parseColor("#14FFFFFF"))
        }, LinearLayout.LayoutParams(-1, dp(1)))

        // Messages Thread Body
        messagesScroll = ScrollView(this).apply {
            isFillViewport = true
        }
        messagesColumn = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(18), dp(16), dp(16))
        }
        renderThreadBubbles(incomingBubbleCol, outgoingBubbleCol, textCol, subCol, isApple, isTooler, isLight)
        messagesScroll.addView(messagesColumn)
        mainCol.addView(messagesScroll, LinearLayout.LayoutParams(-1, 0, 1f))

        // Style-Authentic Bottom Composer Bar
        val composer = if (isApple) {
            buildAppleComposerBar(headerColor, textCol, subCol, outgoingBubbleCol, incomingBubbleCol, isLight, isTooler, botPad)
        } else {
            buildGoogleComposerBar(headerColor, textCol, subCol, outgoingBubbleCol, incomingBubbleCol, isLight, isTooler, botPad)
        }
        mainCol.addView(composer)

        rootFrame.addView(mainCol, FrameLayout.LayoutParams(-1, -1))
        setContentView(rootFrame)

        ViewCompat.setOnApplyWindowInsetsListener(rootFrame) { _, insets ->
            val sys = insets.getInsets(WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.ime())
            if (sys.top != topInsetPx || sys.bottom != bottomInsetPx) {
                topInsetPx = sys.top
                bottomInsetPx = sys.bottom
                header.setPadding(dp(14), maxOf(topInsetPx, dp(28)) + dp(8), dp(14), dp(10))
                composer.setPadding(dp(12), dp(8), dp(12), maxOf(bottomInsetPx, dp(12)) + dp(8))
            }
            insets
        }
    }

    private fun buildAppleMessageHeader(
        headerColor: Int,
        textCol: Int,
        subCol: Int,
        isLight: Boolean,
        topPad: Int
    ): View {
        val iosBlue = if (isLight) Color.parseColor("#007AFF") else Color.parseColor("#0A84FF")
        val bar = FrameLayout(this).apply {
            setBackgroundColor(headerColor)
            setPadding(dp(14), topPad + dp(8), dp(14), dp(10))
        }

        val backBtn = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setOnClickListener { finishCleanly() }
        }
        backBtn.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.CHEVRON_RIGHT, iosBlue))
            rotation = 180f
        }, LinearLayout.LayoutParams(dp(22), dp(22)))
        bar.addView(backBtn, FrameLayout.LayoutParams(-2, dp(40), Gravity.START or Gravity.CENTER_VERTICAL))

        // Centered stacked iOS Memoji/DP + Name >
        val centerCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(54), 0, dp(54), 0)
        }
        val avatarBmp = ToolerCloneEngine.loadCircularAvatarBitmap(dpPath, senderName, accentHex, 128)
        centerCol.addView(ImageView(this).apply {
            setImageBitmap(avatarBmp)
            scaleType = ImageView.ScaleType.CENTER_CROP
        }, LinearLayout.LayoutParams(dp(40), dp(40)))
        centerCol.addView(TextView(this).apply {
            text = "$senderName ›"
            textSize = 12.5f
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            setTextColor(textCol)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            setPadding(0, dp(3), 0, 0)
        })
        bar.addView(centerCol, FrameLayout.LayoutParams(-2, -2, Gravity.CENTER))

        val videoBtn = FrameLayout(this).apply {
            setOnClickListener { triggerFakeCallFromThread() }
        }
        videoBtn.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.VIDEO, iosBlue))
        }, FrameLayout.LayoutParams(dp(24), dp(24), Gravity.CENTER))
        bar.addView(videoBtn, FrameLayout.LayoutParams(dp(40), dp(40), Gravity.END or Gravity.CENTER_VERTICAL))

        return bar
    }

    private fun buildGoogleSamsungToolerHeader(
        headerColor: Int,
        textCol: Int,
        subCol: Int,
        isLight: Boolean,
        isTooler: Boolean,
        topPad: Int
    ): View {
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(headerColor)
            setPadding(dp(12), topPad + dp(8), dp(12), dp(10))
        }

        val backBtn = FrameLayout(this).apply {
            setOnClickListener { finishCleanly() }
        }
        backBtn.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.CHEVRON_RIGHT, textCol))
            rotation = 180f
        }, FrameLayout.LayoutParams(dp(22), dp(22), Gravity.CENTER))
        header.addView(backBtn, LinearLayout.LayoutParams(dp(38), dp(38)))

        val avatarBmp = ToolerCloneEngine.loadCircularAvatarBitmap(dpPath, senderName, accentHex, 128)
        header.addView(ImageView(this).apply {
            setImageBitmap(avatarBmp)
            scaleType = ImageView.ScaleType.CENTER_CROP
        }, LinearLayout.LayoutParams(dp(38), dp(38)).apply { leftMargin = dp(4) })

        val nameCol = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        nameCol.addView(TextView(this).apply {
            text = senderName
            textSize = 16.5f
            typeface = Typeface.create("sans-serif-medium", Typeface.BOLD)
            setTextColor(textCol)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        })
        if (isTooler) {
            nameCol.addView(TextView(this).apply {
                text = "$appLabel • $senderNumber"
                textSize = 11f
                setTextColor(subCol)
                maxLines = 1
                ellipsize = TextUtils.TruncateAt.END
            })
        }
        header.addView(nameCol, LinearLayout.LayoutParams(0, -2, 1f).apply {
            leftMargin = dp(10)
            rightMargin = dp(6)
        })

        // Video Call + Voice Call icons (matches Google Messages Image 1 & Image 2 header!)
        val videoBtn = FrameLayout(this).apply {
            setOnClickListener {
                Toast.makeText(this@ToolerFakeMessageActivity, "Starting video call...", Toast.LENGTH_SHORT).show()
                triggerFakeCallFromThread()
            }
        }
        videoBtn.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.VIDEO, textCol))
        }, FrameLayout.LayoutParams(dp(21), dp(21), Gravity.CENTER))
        header.addView(videoBtn, LinearLayout.LayoutParams(dp(36), dp(36)))

        val callBtn = FrameLayout(this).apply {
            setOnClickListener { triggerFakeCallFromThread() }
        }
        callBtn.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.PHONE_ANSWER, textCol))
        }, FrameLayout.LayoutParams(dp(20), dp(20), Gravity.CENTER))
        header.addView(callBtn, LinearLayout.LayoutParams(dp(36), dp(36)).apply { leftMargin = dp(4) })

        val markReadChip = TextView(this).apply {
            text = "Read"
            textSize = 11.5f
            typeface = Typeface.DEFAULT_BOLD
            setTextColor(if (isLight) Color.parseColor("#0B57D0") else Color.parseColor("#93C5FD"))
            setPadding(dp(9), dp(6), dp(9), dp(6))
            background = roundedShape(
                if (isLight) Color.parseColor("#E3ECFA") else Color.parseColor("#243B64"),
                12
            )
            setOnClickListener {
                if (msgId.isNotBlank()) {
                    ToolerCloneEngine.handleMarkMessageRead(this@ToolerFakeMessageActivity, msgId)
                }
                Toast.makeText(this@ToolerFakeMessageActivity, "Marked as read", Toast.LENGTH_SHORT).show()
                finishCleanly()
            }
        }
        header.addView(markReadChip, LinearLayout.LayoutParams(-2, -2).apply { leftMargin = dp(6) })

        return header
    }

    private fun buildGoogleComposerBar(
        headerColor: Int,
        textCol: Int,
        subCol: Int,
        outgoingCol: Int,
        incomingCol: Int,
        isLight: Boolean,
        isTooler: Boolean,
        botPad: Int
    ): View {
        val pillBg = if (isLight) Color.parseColor("#EFF3F8") else Color.parseColor("#22252E")
        val composer = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(if (isLight) Color.WHITE else Color.parseColor("#121318"))
            setPadding(dp(12), dp(8), dp(12), botPad + dp(8))
        }

        val plusCircle = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(pillBg)
            }
            setOnClickListener {
                Toast.makeText(this@ToolerFakeMessageActivity, "Attachment menu", Toast.LENGTH_SHORT).show()
            }
        }
        plusCircle.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.ADD_CALL, textCol))
        }, FrameLayout.LayoutParams(dp(18), dp(18), Gravity.CENTER))
        composer.addView(plusCircle, LinearLayout.LayoutParams(dp(36), dp(36)).apply { rightMargin = dp(8) })

        val inputWrap = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(14), dp(4), dp(6), dp(4))
            background = roundedShape(pillBg, 24)
        }
        replyInput = EditText(this).apply {
            hint = if (uiStyle == "samsung") "Message" else "RCS message"
            setHintTextColor(subCol)
            setTextColor(textCol)
            textSize = 14.5f
            background = null
            setPadding(0, dp(6), dp(6), dp(6))
            maxLines = 4
        }
        inputWrap.addView(replyInput, LinearLayout.LayoutParams(0, -2, 1f))

        val sendBtn = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(outgoingCol)
            }
            setOnClickListener { sendCurrentReply(incomingCol, outgoingCol, textCol, subCol, false, isTooler, isLight) }
        }
        sendBtn.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.CHEVRON_RIGHT, Color.WHITE))
        }, FrameLayout.LayoutParams(dp(18), dp(18), Gravity.CENTER))
        inputWrap.addView(sendBtn, LinearLayout.LayoutParams(dp(34), dp(34)))

        composer.addView(inputWrap, LinearLayout.LayoutParams(0, -2, 1f))
        return composer
    }

    private fun buildAppleComposerBar(
        headerColor: Int,
        textCol: Int,
        subCol: Int,
        outgoingCol: Int,
        incomingCol: Int,
        isLight: Boolean,
        isTooler: Boolean,
        botPad: Int
    ): View {
        val composer = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(if (isLight) Color.WHITE else Color.BLACK)
            setPadding(dp(12), dp(8), dp(12), botPad + dp(8))
        }

        val addCircle = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(if (isLight) Color.parseColor("#E9E9EB") else Color.parseColor("#262629"))
            }
            setOnClickListener {
                Toast.makeText(this@ToolerFakeMessageActivity, "iMessage Apps", Toast.LENGTH_SHORT).show()
            }
        }
        addCircle.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.ADD_CALL, subCol))
        }, FrameLayout.LayoutParams(dp(18), dp(18), Gravity.CENTER))
        composer.addView(addCircle, LinearLayout.LayoutParams(dp(34), dp(34)).apply { rightMargin = dp(8) })

        val capsule = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(14), dp(3), dp(5), dp(3))
            background = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                cornerRadius = dpF(22f)
                setColor(if (isLight) Color.WHITE else Color.parseColor("#1C1C1E"))
                setStroke(dp(1), if (isLight) Color.parseColor("#D1D1D6") else Color.parseColor("#38383A"))
            }
        }
        replyInput = EditText(this).apply {
            hint = "iMessage"
            setHintTextColor(subCol)
            setTextColor(textCol)
            textSize = 14.5f
            background = null
            setPadding(0, dp(6), dp(6), dp(6))
            maxLines = 4
        }
        capsule.addView(replyInput, LinearLayout.LayoutParams(0, -2, 1f))

        val sendBtn = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(outgoingCol)
            }
            setOnClickListener { sendCurrentReply(incomingCol, outgoingCol, textCol, subCol, true, isTooler, isLight) }
        }
        sendBtn.addView(ImageView(this).apply {
            setImageDrawable(ToolerCallIconDrawable(ToolerCallIconDrawable.Kind.CHEVRON_RIGHT, Color.WHITE))
            rotation = -90f
        }, FrameLayout.LayoutParams(dp(18), dp(18), Gravity.CENTER))
        capsule.addView(sendBtn, LinearLayout.LayoutParams(dp(30), dp(30)))

        composer.addView(capsule, LinearLayout.LayoutParams(0, -2, 1f))
        return composer
    }

    private fun sendCurrentReply(
        incomingCol: Int,
        outgoingCol: Int,
        textCol: Int,
        subCol: Int,
        isApple: Boolean,
        isTooler: Boolean,
        isLight: Boolean
    ) {
        val txt = replyInput.text.toString().trim()
        if (txt.isEmpty()) return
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
        renderThreadBubbles(incomingCol, outgoingCol, textCol, subCol, isApple, isTooler, isLight)
        messagesScroll.post { messagesScroll.fullScroll(View.FOCUS_DOWN) }
    }

    private fun renderThreadBubbles(
        incomingCol: Int,
        outgoingCol: Int,
        textCol: Int,
        subCol: Int,
        isApple: Boolean,
        isTooler: Boolean,
        isLight: Boolean
    ) {
        messagesColumn.removeAllViews()

        val timeFmt = SimpleDateFormat("hh:mm a", Locale.getDefault()).format(Date(timestampMs))
        if (isApple) {
            messagesColumn.addView(TextView(this).apply {
                text = "iMessage"
                textSize = 11f
                typeface = Typeface.DEFAULT_BOLD
                setTextColor(subCol)
                gravity = Gravity.CENTER
            })
        }
        messagesColumn.addView(TextView(this).apply {
            text = "Today · $timeFmt"
            textSize = 11.5f
            setTextColor(subCol)
            gravity = Gravity.CENTER
            setPadding(0, dp(2), 0, dp(14))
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
                val r = dpF(20f)
                val tailR = if (isApple) dpF(5f) else dpF(16f)
                cornerRadii = floatArrayOf(r, r, r, r, r, r, tailR, tailR)
                setColor(incomingCol)
                if (isTooler) {
                    setStroke(dp(1), if (isLight) Color.parseColor("#E2DCCF") else Color.parseColor("#2E3348"))
                }
            }
        }
        inRow.addView(inBubble, LinearLayout.LayoutParams(-2, -2).apply {
            rightMargin = dp(56)
        })
        messagesColumn.addView(inRow, LinearLayout.LayoutParams(-1, -2).apply {
            bottomMargin = dp(10)
        })

        // Outgoing reply bubbles
        for ((idx, reply) in replyHistory.withIndex()) {
            val outRow = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.END
            }
            val outBubble = TextView(this).apply {
                text = reply
                textSize = 15f
                setTextColor(Color.WHITE)
                setPadding(dp(15), dp(11), dp(15), dp(11))
                background = GradientDrawable().apply {
                    shape = GradientDrawable.RECTANGLE
                    val r = dpF(20f)
                    val tailR = if (isApple) dpF(5f) else dpF(16f)
                    cornerRadii = floatArrayOf(r, r, r, r, tailR, tailR, r, r)
                    setColor(outgoingCol)
                }
            }
            outRow.addView(outBubble, LinearLayout.LayoutParams(-2, -2).apply {
                leftMargin = dp(56)
            })
            messagesColumn.addView(outRow, LinearLayout.LayoutParams(-1, -2).apply {
                bottomMargin = dp(4)
            })

            if (idx == replyHistory.lastIndex) {
                val statusStr = if (isApple) "Delivered" else "$timeFmt • RCS"
                messagesColumn.addView(TextView(this).apply {
                    text = statusStr
                    textSize = 10.5f
                    setTextColor(subCol)
                    gravity = Gravity.END
                    setPadding(0, 0, dp(4), dp(8))
                })
            }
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
