package com.tooler.tooler

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.graphics.Color
import android.widget.RemoteViews
import org.json.JSONObject
import kotlin.math.roundToInt

class ToolerWeatherWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            updateWidget(context, appWidgetManager, appWidgetId)
        }
    }

    companion object {
        private const val FLUTTER_PREFS = "FlutterSharedPreferences"
        private const val WEATHER_CACHE_KEY = "flutter.tooler_cached_weather_telemetry_v2"

        private fun formatLocation(cityRaw: String, countryRaw: String): String {
            val city = cityRaw.trim()
            val country = countryRaw.trim()
            if (city.isEmpty()) return if (country.isNotEmpty()) country else "Live Location"
            if (country.isEmpty() || city.equals("live location", ignoreCase = true)) return city
            return "$city, $country"
        }

        fun updateAllWidgets(context: Context) {
            val mgr = AppWidgetManager.getInstance(context)
            val ids = mgr.getAppWidgetIds(
                ComponentName(context, ToolerWeatherWidgetProvider::class.java)
            )
            for (id in ids) {
                updateWidget(context, mgr, id)
            }
        }

        fun updateWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int
        ) {
            try {
                val views = RemoteViews(context.packageName, R.layout.widget_tooler_weather)
                val palette = ToolerWidgetRenderer.resolvePalette(context, "weather")

                val prefs = context.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
                val raw = prefs.getString(WEATHER_CACHE_KEY, null)

                var locationText = "Live Location"
                var tempC = 28
                var feelsC = 29
                var condition = "Sunny"
                var aqi = 72
                var aqiStatus = "Moderate"
                var aqiColor = Color.parseColor("#F59E0B")
                var humidity = 52
                var windKmh = 9

                if (!raw.isNullOrEmpty()) {
                    try {
                        val json = JSONObject(raw)
                        locationText = formatLocation(
                            json.optString("city", "Live Location"),
                            json.optString("country", "")
                        )
                        tempC = json.optDouble("temperatureC", 28.0).roundToInt()
                        feelsC = json.optDouble("apparentTempC", tempC.toDouble()).roundToInt()
                        condition = json.optString("condition", "Clear").ifBlank { "Clear" }
                        aqi = json.optInt("aqi", 72)
                        aqiStatus = json.optString("aqiStatus", "Moderate").ifBlank { "Moderate" }
                        val cachedAqiCol = json.optLong("aqiColor", -1L)
                        if (cachedAqiCol != -1L) {
                            aqiColor = cachedAqiCol.toInt()
                        }
                        humidity = json.optDouble("humidity", 52.0).roundToInt()
                        windKmh = json.optDouble("windSpeedKmH", 9.0).roundToInt()
                    } catch (_: Throwable) {}
                }

                ToolerWidgetRenderer.applyCardStyle(
                    views = views,
                    fillId = R.id.widget_weather_bg,
                    borderId = R.id.widget_weather_border,
                    palette = palette
                )

                val secondaryInk = ToolerWidgetRenderer.withAlpha(palette.ink, 178)
                views.setTextViewText(R.id.widget_weather_location, locationText)
                views.setTextColor(R.id.widget_weather_location, palette.ink)
                views.setInt(R.id.widget_weather_icon, "setColorFilter", palette.primary)

                views.setTextViewText(R.id.widget_weather_aqi, "AQI $aqi")
                views.setTextColor(R.id.widget_weather_aqi, aqiColor)
                ToolerWidgetRenderer.applyBadgeStyle(
                    views = views,
                    fillId = R.id.widget_weather_aqi_bg,
                    primaryColor = aqiColor,
                    isDark = palette.isDark
                )

                views.setTextViewText(R.id.widget_weather_temp, "${tempC}°C")
                views.setTextColor(R.id.widget_weather_temp, palette.primary)
                views.setTextViewText(R.id.widget_weather_condition, condition)
                views.setTextColor(R.id.widget_weather_condition, palette.ink)
                views.setTextViewText(R.id.widget_weather_source, "$aqiStatus Air")
                views.setTextColor(R.id.widget_weather_source, secondaryInk)

                ToolerWidgetRenderer.applyInnerBoxStyle(
                    views = views,
                    fillId = R.id.widget_weather_tray_bg,
                    borderId = R.id.widget_weather_tray_border,
                    fillColor = palette.bubbleBg,
                    borderColor = palette.border
                )
                val dividerColor = ToolerWidgetRenderer.withAlpha(palette.border, 200)
                views.setInt(R.id.widget_weather_div1, "setBackgroundColor", dividerColor)
                views.setInt(R.id.widget_weather_div2, "setBackgroundColor", dividerColor)

                views.setTextViewText(R.id.widget_weather_feels_val, "${feelsC}°C")
                views.setTextColor(R.id.widget_weather_feels_val, palette.ink)
                views.setTextColor(R.id.widget_weather_feels_lbl, secondaryInk)

                views.setTextViewText(R.id.widget_weather_hum_val, "$humidity%")
                views.setTextColor(R.id.widget_weather_hum_val, palette.ink)
                views.setTextColor(R.id.widget_weather_hum_lbl, secondaryInk)

                views.setTextViewText(R.id.widget_weather_wind_val, "$windKmh km/h")
                views.setTextColor(R.id.widget_weather_wind_val, palette.ink)
                views.setTextColor(R.id.widget_weather_wind_lbl, secondaryInk)

                val launchPi = ToolerWidgetRenderer.buildLaunchPendingIntent(context, "weather", 610)
                views.setOnClickPendingIntent(R.id.widget_weather_click_area, launchPi)

                appWidgetManager.updateAppWidget(appWidgetId, views)
            } catch (e: Throwable) {
                android.util.Log.e("ToolerWeatherWidget", "Error updating weather widget $appWidgetId: ${e.message}", e)
            }
        }
    }
}
