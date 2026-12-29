package com.tooler.tooler

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.util.Locale
import kotlin.math.roundToInt

/**
 * TOOLER CLOCK HOME SCREEN WIDGET PROVIDER
 * ---------------------------------------------------------------------------
 * Supports two user-selectable layouts configured from inside Tooler:
 * 1) Full Circular mode (`clockStyle == "circular"`): pure circular AnalogClock
 * 2) Number mode (`clockStyle == "digital"`): Tooler Home Screen hero layout
 *    with toggleable Day & Date, Weather pill (Temp • City • AQI),
 *    and Steps pill (Steps • Distance • Calories).
 */
class ToolerClockWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        if (ToolerWidgetRenderer.getClockShowSteps(context)) {
            ToolerStepSyncJobService.schedule(context)
        }
        for (appWidgetId in appWidgetIds) {
            updateWidget(context, appWidgetManager, appWidgetId)
        }
        if (ToolerWidgetRenderer.getClockStyle(context) == "digital" &&
            ToolerWidgetRenderer.getClockShowSteps(context)
        ) {
            val pending = goAsync()
            ToolerStepService.syncHardwareSnapshotOnce(context) {
                try {
                    for (appWidgetId in appWidgetIds) {
                        updateWidget(context, appWidgetManager, appWidgetId)
                    }
                } finally {
                    try {
                        pending.finish()
                    } catch (_: Throwable) {}
                }
            }
        }
    }

    override fun onReceive(context: Context, intent: android.content.Intent) {
        val action = intent.action
        if (action == android.content.Intent.ACTION_DATE_CHANGED ||
            action == android.content.Intent.ACTION_TIME_CHANGED ||
            action == android.content.Intent.ACTION_TIMEZONE_CHANGED
        ) {
            updateAllWidgets(context)
            return
        }
        super.onReceive(context, intent)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        updateWidget(context, appWidgetManager, appWidgetId, newOptions)
    }

    companion object {
        private const val WEATHER_CACHE_KEY = "flutter.tooler_cached_weather_telemetry_v2"
        private const val FX_RATES_CACHE_KEY = "flutter.tooler_cached_fx_rates"
        private const val FX_FROM_KEY = "flutter.tooler_fx_last_from_currency"
        private const val FX_TO_KEY = "flutter.tooler_fx_last_to_currency"

        private val DEFAULT_FX_RATES = mapOf(
            "USD" to 1.0, "INR" to 84.38, "EUR" to 0.95, "GBP" to 0.79,
            "JPY" to 154.60, "AED" to 3.67, "SAR" to 3.75, "CAD" to 1.40,
            "AUD" to 1.54, "CHF" to 0.88, "SGD" to 1.34, "CNY" to 7.24,
            "NZD" to 1.70, "KWD" to 0.31, "QAR" to 3.64, "OMR" to 0.38,
            "BHD" to 0.38, "KRW" to 1395.0, "BRL" to 5.75, "TRY" to 34.40,
            "RUB" to 98.20, "ZAR" to 18.10, "THB" to 34.80, "MYR" to 4.46,
            "IDR" to 15850.0, "PKR" to 278.20, "BDT" to 119.50, "PHP" to 58.70,
            "VND" to 25380.0, "EGP" to 49.30, "MXN" to 20.40, "HKD" to 7.78
        )

        private val CURRENCY_SYMBOLS = mapOf(
            "USD" to "$", "INR" to "₹", "EUR" to "€", "GBP" to "£",
            "JPY" to "¥", "AED" to "د.إ", "SAR" to "﷼", "CAD" to "C$",
            "AUD" to "A$", "CHF" to "Fr", "SGD" to "S$", "CNY" to "¥",
            "NZD" to "NZ$", "KWD" to "KD", "QAR" to "QR", "OMR" to "RO",
            "BHD" to "BD", "KRW" to "₩", "BRL" to "R$", "TRY" to "₺",
            "RUB" to "₽", "ZAR" to "R", "THB" to "฿", "MYR" to "RM",
            "IDR" to "Rp", "PKR" to "Rs", "BDT" to "৳", "PHP" to "₱",
            "VND" to "₫", "EGP" to "E£", "MXN" to "Mex$", "HKD" to "HK$"
        )

        fun updateAllWidgets(context: Context) {
            try {
                val mgr = AppWidgetManager.getInstance(context)
                val ids = mgr.getAppWidgetIds(
                    ComponentName(context, ToolerClockWidgetProvider::class.java)
                )
                for (id in ids) {
                    updateWidget(context, mgr, id)
                }
            } catch (_: Throwable) {}
        }

        fun updateWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
            options: Bundle? = null
        ) {
            try {
                val views = RemoteViews(context.packageName, R.layout.widget_tooler_clock)
                val palette = ToolerWidgetRenderer.resolvePalette(context, "clock")
                val clockStyle = ToolerWidgetRenderer.getClockStyle(context)
                val clockLaunchPi = ToolerWidgetRenderer.buildLaunchPendingIntent(context, "alarm", 610)

                if (clockStyle == "circular") {
                    views.setViewVisibility(R.id.widget_clock_circular_container, View.VISIBLE)
                    views.setViewVisibility(R.id.widget_clock_digital_container, View.GONE)

                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        views.setViewVisibility(R.id.widget_clock_analog_light, View.VISIBLE)
                        views.setViewVisibility(R.id.widget_clock_analog_dark, View.GONE)

                        val opts = options ?: appWidgetManager.getAppWidgetOptions(appWidgetId)
                        val isLandscape = context.resources.configuration.orientation ==
                            android.content.res.Configuration.ORIENTATION_LANDSCAPE
                        val minW = opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
                        val maxW = opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 0)
                        val minH = opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0)
                        val maxH = opts.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0)
                        val wDp = (if (isLandscape) maxW.takeIf { it > 0 } ?: minW else minW.takeIf { it > 0 } ?: maxW)
                            .takeIf { it > 0 } ?: 160
                        val hDp = (if (isLandscape) minH.takeIf { it > 0 } ?: maxH else maxH.takeIf { it > 0 } ?: minH)
                            .takeIf { it > 0 } ?: 160
                        val targetDp = (kotlin.math.min(wDp, hDp) - 2).coerceAtLeast(96).toFloat()
                        val displayDensity = context.resources.displayMetrics.density.coerceAtLeast(1f)
                        val renderPx = (targetDp * displayDensity).roundToInt().coerceIn(640, 1024)

                        // Compress crisp high-res vectors to lossless PNG so Binder parcel stays well under 1MB
                        val dialBmp = ToolerWidgetRenderer.renderClockDialBitmap(
                            sizePx = renderPx,
                            palette = palette,
                            dialMarkers = ToolerWidgetRenderer.getClockDialMarkers(context),
                            showDayWindow = ToolerWidgetRenderer.getClockShowDayWindow(context),
                            showDateWindow = ToolerWidgetRenderer.getClockShowDateWindow(context),
                            windowPosition = ToolerWidgetRenderer.getClockWindowPosition(context),
                            showDayNightPhase = ToolerWidgetRenderer.getClockShowDayNightPhase(context),
                            calendar = java.util.Calendar.getInstance()
                        )
                        val hourBmp = ToolerWidgetRenderer.renderClockHandBitmap(
                            renderPx, 0.036f, 0.24f, palette.ink
                        )
                        val minBmp = ToolerWidgetRenderer.renderClockHandBitmap(
                            renderPx, 0.024f, 0.34f, palette.ink
                        )
                        val secBmp = ToolerWidgetRenderer.renderClockSecondHandBitmap(
                            renderPx, palette
                        )

                        views.setIcon(R.id.widget_clock_analog_light, "setDial", ToolerWidgetRenderer.toCrispPngIcon(dialBmp))
                        views.setIcon(R.id.widget_clock_analog_light, "setHourHand", ToolerWidgetRenderer.toCrispPngIcon(hourBmp))
                        views.setIcon(R.id.widget_clock_analog_light, "setMinuteHand", ToolerWidgetRenderer.toCrispPngIcon(minBmp))
                        views.setIcon(R.id.widget_clock_analog_light, "setSecondHand", ToolerWidgetRenderer.toCrispPngIcon(secBmp))
                        dialBmp.recycle()
                        hourBmp.recycle()
                        minBmp.recycle()
                        secBmp.recycle()
                    } else {
                        views.setViewVisibility(
                            R.id.widget_clock_analog_light,
                            if (palette.isDark) View.GONE else View.VISIBLE
                        )
                        views.setViewVisibility(
                            R.id.widget_clock_analog_dark,
                            if (palette.isDark) View.VISIBLE else View.GONE
                        )
                    }

                    views.setOnClickPendingIntent(R.id.widget_clock_circular_container, clockLaunchPi)
                    appWidgetManager.updateAppWidget(appWidgetId, views)
                    return
                }

                // Mode 2: Number Clock matching Tooler Home Screen
                views.setViewVisibility(R.id.widget_clock_circular_container, View.GONE)
                views.setViewVisibility(R.id.widget_clock_digital_container, View.VISIBLE)

                ToolerWidgetRenderer.applyCardStyle(
                    views = views,
                    fillId = R.id.widget_clock_bg,
                    borderId = R.id.widget_clock_border,
                    palette = palette
                )

                views.setTextColor(R.id.widget_clock_time, palette.ink)
                views.setTextColor(R.id.widget_clock_sec, palette.primary)
                views.setTextColor(R.id.widget_clock_ampm, palette.primary)

                val is24Hour = android.text.format.DateFormat.is24HourFormat(context)
                views.setViewVisibility(
                    R.id.widget_clock_ampm_container,
                    if (is24Hour) View.GONE else View.VISIBLE
                )
                if (!is24Hour) {
                    ToolerWidgetRenderer.applyBadgeStyle(
                        views = views,
                        fillId = R.id.widget_clock_ampm_bg,
                        primaryColor = palette.primary,
                        isDark = palette.isDark
                    )
                }

                val secondaryInk = ToolerWidgetRenderer.withAlpha(palette.ink, 180)

                // 2. Day & Date toggle
                val showDate = ToolerWidgetRenderer.getClockShowDate(context)
                views.setViewVisibility(
                    R.id.widget_clock_date,
                    if (showDate) View.VISIBLE else View.GONE
                )
                views.setTextColor(R.id.widget_clock_date, secondaryInk)

                val flutterPrefs =
                    context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val pillFill = if (palette.isDark) Color.parseColor("#242733") else palette.bubbleBg

                // 3. Weather toggle (below Day & Date)
                val showWeather = ToolerWidgetRenderer.getClockShowWeather(context)
                views.setViewVisibility(
                    R.id.widget_clock_weather_pill,
                    if (showWeather) View.VISIBLE else View.GONE
                )
                if (showWeather) {
                    var city = "Live Location"
                    var tempRound = 28
                    var isDay = true
                    var aqi = 72
                    var aqiColor = Color.parseColor("#F59E0B")
                    try {
                        val rawWeather = flutterPrefs.getString(WEATHER_CACHE_KEY, null)
                        if (!rawWeather.isNullOrEmpty()) {
                            val json = JSONObject(rawWeather)
                            city = json.optString("city", city)
                            tempRound = json.optDouble("temperatureC", 28.0).roundToInt()
                            isDay = json.optBoolean("isDay", true)
                            aqi = json.optInt("aqi", 72)
                            val cachedAqiCol = json.optLong("aqiColor", -1L)
                            if (cachedAqiCol != -1L) {
                                aqiColor = cachedAqiCol.toInt()
                            }
                        }
                    } catch (_: Exception) {}

                    ToolerWidgetRenderer.applyPillStyle(
                        views = views,
                        fillId = R.id.widget_clock_weather_bg,
                        borderId = R.id.widget_clock_weather_border,
                        fillColor = pillFill,
                        borderColor = palette.border
                    )
                    ToolerWidgetRenderer.setCrispImageViewBitmap(
                        views,
                        R.id.widget_clock_weather_icon,
                        ToolerWidgetRenderer.renderWeatherStatusIconBitmap(128, isDay, palette.primary)
                    )
                    views.setTextViewText(R.id.widget_clock_weather_temp, "$tempRound°C")
                    views.setTextColor(R.id.widget_clock_weather_temp, palette.ink)
                    views.setTextColor(R.id.widget_clock_weather_dot1, secondaryInk)
                    views.setTextViewText(R.id.widget_clock_weather_city, city)
                    views.setTextColor(R.id.widget_clock_weather_city, palette.ink)
                    views.setTextColor(R.id.widget_clock_weather_dot2, secondaryInk)
                    views.setTextViewText(R.id.widget_clock_weather_aqi, "AQI $aqi")
                    views.setTextColor(R.id.widget_clock_weather_aqi, aqiColor)

                    views.setOnClickPendingIntent(
                        R.id.widget_clock_weather_pill,
                        ToolerWidgetRenderer.buildLaunchPendingIntent(context, "weather", 611)
                    )
                }

                // 4. Steps toggle (below Weather)
                val showSteps = ToolerWidgetRenderer.getClockShowSteps(context)
                views.setViewVisibility(
                    R.id.widget_clock_steps_pill,
                    if (showSteps) View.VISIBLE else View.GONE
                )
                if (showSteps) {
                    ToolerStepService.loadPersistedIntoMemory(context)
                    ToolerStepService.checkDayRolloverStatic(context)
                    val steps = if (ToolerStepService.liveTodaySteps > 0) {
                        ToolerStepService.liveTodaySteps
                    } else {
                        ToolerStepService.readPrefInt(flutterPrefs, ToolerStepService.KEY_TODAY_STEPS, 0)
                    }
                    val distKm = if (ToolerStepService.liveDistanceKm > 0) {
                        ToolerStepService.liveDistanceKm
                    } else {
                        (steps * 0.762) / 1000.0
                    }
                    val calories = (steps * 0.042).roundToInt()

                    ToolerWidgetRenderer.applyPillStyle(
                        views = views,
                        fillId = R.id.widget_clock_steps_bg,
                        borderId = R.id.widget_clock_steps_border,
                        fillColor = pillFill,
                        borderColor = palette.border
                    )
                    ToolerWidgetRenderer.setCrispImageViewBitmap(
                        views,
                        R.id.widget_clock_steps_walk_icon,
                        ToolerWidgetRenderer.renderWalkPillIconBitmap(128)
                    )
                    views.setTextViewText(
                        R.id.widget_clock_steps_count,
                        String.format(Locale.US, "%,d", steps)
                    )
                    views.setTextColor(R.id.widget_clock_steps_count, palette.ink)
                    views.setTextColor(R.id.widget_clock_steps_dot1, secondaryInk)

                    ToolerWidgetRenderer.setCrispImageViewBitmap(
                        views,
                        R.id.widget_clock_steps_dist_icon,
                        ToolerWidgetRenderer.renderDistancePillIconBitmap(128)
                    )
                    views.setTextViewText(
                        R.id.widget_clock_steps_dist,
                        String.format(Locale.US, "%.1fkm", distKm)
                    )
                    views.setTextColor(R.id.widget_clock_steps_dist, palette.ink)
                    views.setTextColor(R.id.widget_clock_steps_dot2, secondaryInk)

                    ToolerWidgetRenderer.setCrispImageViewBitmap(
                        views,
                        R.id.widget_clock_steps_cal_icon,
                        ToolerWidgetRenderer.renderFlameMetricIconBitmap(128, palette)
                    )
                    views.setTextViewText(R.id.widget_clock_steps_cal, "$calories kcal")
                    views.setTextColor(R.id.widget_clock_steps_cal, Color.parseColor("#F97316"))

                    views.setOnClickPendingIntent(
                        R.id.widget_clock_steps_pill,
                        ToolerWidgetRenderer.buildLaunchPendingIntent(context, "steps", 612)
                    )
                }

                // 5. Currency Converter toggle (below Steps)
                val showCurrency = ToolerWidgetRenderer.getClockShowCurrency(context)
                views.setViewVisibility(
                    R.id.widget_clock_currency_pill,
                    if (showCurrency) View.VISIBLE else View.GONE
                )
                if (showCurrency) {
                    val fromCode = (flutterPrefs.getString(FX_FROM_KEY, "USD") ?: "USD")
                        .trim().uppercase(Locale.US).ifEmpty { "USD" }
                    val toCode = (flutterPrefs.getString(FX_TO_KEY, "INR") ?: "INR")
                        .trim().uppercase(Locale.US).ifEmpty { "INR" }
                    var fromRate = DEFAULT_FX_RATES[fromCode] ?: 1.0
                    var toRate = DEFAULT_FX_RATES[toCode] ?: 1.0
                    try {
                        val rawRates = flutterPrefs.getString(FX_RATES_CACHE_KEY, null)
                        if (!rawRates.isNullOrEmpty()) {
                            val json = JSONObject(rawRates)
                            if (json.has(fromCode)) {
                                fromRate = json.optDouble(fromCode, fromRate)
                            }
                            if (json.has(toCode)) {
                                toRate = json.optDouble(toCode, toRate)
                            }
                        }
                    } catch (_: Exception) {}
                    val pairRate = if (fromRate > 0.0) toRate / fromRate else toRate
                    val rateText = if (pairRate > 0.0 && pairRate < 0.1) {
                        String.format(Locale.US, "%.4f", pairRate)
                    } else {
                        String.format(Locale.US, "%.2f", pairRate)
                    }
                    val fromSym = CURRENCY_SYMBOLS[fromCode]
                    val toSym = CURRENCY_SYMBOLS[toCode]
                    val pairLabel = if (fromSym != null && toSym != null && (fromSym != toSym || fromCode == toCode)) {
                        "${fromSym}1 = $toSym$rateText"
                    } else {
                        "1 $fromCode = $rateText $toCode"
                    }

                    ToolerWidgetRenderer.applyPillStyle(
                        views = views,
                        fillId = R.id.widget_clock_currency_bg,
                        borderId = R.id.widget_clock_currency_border,
                        fillColor = pillFill,
                        borderColor = palette.border
                    )
                    ToolerWidgetRenderer.setCrispImageViewBitmap(
                        views,
                        R.id.widget_clock_currency_icon,
                        ToolerWidgetRenderer.renderCurrencyPillIconBitmap(128, palette.primary)
                    )
                    views.setTextViewText(R.id.widget_clock_currency_text, pairLabel)
                    views.setTextColor(R.id.widget_clock_currency_text, palette.ink)

                    views.setOnClickPendingIntent(
                        R.id.widget_clock_currency_pill,
                        ToolerWidgetRenderer.buildLaunchPendingIntent(context, "currency", 613)
                    )
                }

                views.setOnClickPendingIntent(R.id.widget_clock_digital_click_area, clockLaunchPi)
                appWidgetManager.updateAppWidget(appWidgetId, views)
            } catch (e: Exception) {
                android.util.Log.e("ToolerClockWidget", "Error updating clock widget $appWidgetId: ${e.message}", e)
            }
        }
    }
}
