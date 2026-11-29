package com.tooler.tooler

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.SharedPreferences
import android.graphics.Color
import android.graphics.drawable.Icon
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

        private fun getSafePrefInt(prefs: SharedPreferences, key: String, defVal: Int = 0): Int {
            return try {
                prefs.getInt(key, defVal)
            } catch (_: Exception) {
                try {
                    prefs.getLong(key, defVal.toLong()).toInt()
                } catch (_: Exception) {
                    try {
                        prefs.getString(key, null)?.toIntOrNull() ?: defVal
                    } catch (_: Exception) {
                        defVal
                    }
                }
            }
        }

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
                val palette = ToolerWidgetRenderer.resolvePalette(context)
                val clockStyle = ToolerWidgetRenderer.getClockStyle(context)
                val clockLaunchPi = ToolerWidgetRenderer.buildLaunchPendingIntent(context, "alarm", 610)

                if (clockStyle == "circular") {
                    views.setViewVisibility(R.id.widget_clock_circular_container, View.VISIBLE)
                    views.setViewVisibility(R.id.widget_clock_digital_container, View.GONE)

                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        views.setViewVisibility(R.id.widget_clock_analog_light, View.VISIBLE)
                        views.setViewVisibility(R.id.widget_clock_analog_dark, View.GONE)

                        val dialSize = 160
                        val dialBmp = ToolerWidgetRenderer.renderClockDialBitmap(dialSize, palette)
                        val hourBmp = ToolerWidgetRenderer.renderClockHandBitmap(
                            dialSize, 0.036f, 0.24f, palette.ink
                        )
                        val minBmp = ToolerWidgetRenderer.renderClockHandBitmap(
                            dialSize, 0.024f, 0.34f, palette.ink
                        )
                        val secBmp = ToolerWidgetRenderer.renderClockSecondHandBitmap(dialSize, palette)

                        views.setIcon(R.id.widget_clock_analog_light, "setDial", Icon.createWithBitmap(dialBmp))
                        views.setIcon(R.id.widget_clock_analog_light, "setHourHand", Icon.createWithBitmap(hourBmp))
                        views.setIcon(R.id.widget_clock_analog_light, "setMinuteHand", Icon.createWithBitmap(minBmp))
                        views.setIcon(R.id.widget_clock_analog_light, "setSecondHand", Icon.createWithBitmap(secBmp))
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

                val bgBmp = ToolerWidgetRenderer.renderRoundedCardBackground(360, 210, 28f, palette)
                views.setImageViewBitmap(R.id.widget_clock_bg, bgBmp)

                views.setTextColor(R.id.widget_clock_time, palette.ink)
                views.setTextColor(R.id.widget_clock_sec, palette.primary)
                views.setTextColor(R.id.widget_clock_ampm, palette.primary)

                val amPmTint = Color.argb(
                    36,
                    Color.red(palette.primary),
                    Color.green(palette.primary),
                    Color.blue(palette.primary)
                )
                views.setImageViewBitmap(
                    R.id.widget_clock_ampm_bg,
                    ToolerWidgetRenderer.renderSolidPillBitmap(64, 28, 10f, amPmTint)
                )

                val secondaryInk = Color.argb(
                    168,
                    Color.red(palette.ink),
                    Color.green(palette.ink),
                    Color.blue(palette.ink)
                )

                // 2. Day & Date toggle
                val showDate = ToolerWidgetRenderer.getClockShowDate(context)
                views.setViewVisibility(
                    R.id.widget_clock_date,
                    if (showDate) View.VISIBLE else View.GONE
                )
                views.setTextColor(R.id.widget_clock_date, secondaryInk)

                val flutterPrefs =
                    context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val pillFill = if (palette.isDark) Color.parseColor("#1E1E22") else palette.bubbleBg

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

                    views.setImageViewBitmap(
                        R.id.widget_clock_weather_bg,
                        ToolerWidgetRenderer.renderSolidPillBitmap(240, 36, 12f, pillFill, palette.border)
                    )
                    views.setImageViewBitmap(
                        R.id.widget_clock_weather_icon,
                        ToolerWidgetRenderer.renderWeatherStatusIconBitmap(32, isDay, palette.primary)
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
                    val steps = if (ToolerStepService.liveTodaySteps > 0) {
                        ToolerStepService.liveTodaySteps
                    } else {
                        getSafePrefInt(flutterPrefs, "flutter.tooler_steps_today_count_v2", 0)
                    }
                    val distKm = if (ToolerStepService.liveDistanceKm > 0) {
                        ToolerStepService.liveDistanceKm
                    } else {
                        (steps * 0.762) / 1000.0
                    }
                    val calories = (steps * 0.042).roundToInt()

                    views.setImageViewBitmap(
                        R.id.widget_clock_steps_bg,
                        ToolerWidgetRenderer.renderSolidPillBitmap(240, 36, 12f, pillFill, palette.border)
                    )
                    views.setImageViewBitmap(
                        R.id.widget_clock_steps_walk_icon,
                        ToolerWidgetRenderer.renderWalkPillIconBitmap(30)
                    )
                    views.setTextViewText(
                        R.id.widget_clock_steps_count,
                        String.format(Locale.US, "%,d", steps)
                    )
                    views.setTextColor(R.id.widget_clock_steps_count, palette.ink)
                    views.setTextColor(R.id.widget_clock_steps_dot1, secondaryInk)

                    views.setImageViewBitmap(
                        R.id.widget_clock_steps_dist_icon,
                        ToolerWidgetRenderer.renderDistancePillIconBitmap(28)
                    )
                    views.setTextViewText(
                        R.id.widget_clock_steps_dist,
                        String.format(Locale.US, "%.1fkm", distKm)
                    )
                    views.setTextColor(R.id.widget_clock_steps_dist, palette.ink)
                    views.setTextColor(R.id.widget_clock_steps_dot2, secondaryInk)

                    views.setImageViewBitmap(
                        R.id.widget_clock_steps_cal_icon,
                        ToolerWidgetRenderer.renderFlameMetricIconBitmap(28, palette)
                    )
                    views.setTextViewText(R.id.widget_clock_steps_cal, "$calories kcal")
                    views.setTextColor(R.id.widget_clock_steps_cal, Color.parseColor("#F97316"))

                    views.setOnClickPendingIntent(
                        R.id.widget_clock_steps_pill,
                        ToolerWidgetRenderer.buildLaunchPendingIntent(context, "steps", 612)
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
