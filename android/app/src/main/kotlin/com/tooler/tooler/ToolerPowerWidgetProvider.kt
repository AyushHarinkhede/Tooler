package com.tooler.tooler

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Color
import android.os.BatteryManager
import android.os.Bundle
import android.widget.RemoteViews
import java.util.Locale

/**
 * TOOLER 2x2 BATTERY / POWER HOME SCREEN WIDGET PROVIDER
 * ---------------------------------------------------------------------------
 * Displays live offline battery telemetry from Android's sticky
 * ACTION_BATTERY_CHANGED intent: percentage ring gauge, charging/health status,
 * battery temperature (°C), and voltage (V). Tapping opens Tooler's Power sheet.
 */
class ToolerPowerWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            updateWidget(context, appWidgetManager, appWidgetId)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        if (action == Intent.ACTION_POWER_CONNECTED ||
            action == Intent.ACTION_POWER_DISCONNECTED ||
            action == Intent.ACTION_BATTERY_LOW ||
            action == Intent.ACTION_BATTERY_OKAY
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
        fun updateAllWidgets(context: Context) {
            try {
                val mgr = AppWidgetManager.getInstance(context)
                val ids = mgr.getAppWidgetIds(
                    ComponentName(context, ToolerPowerWidgetProvider::class.java)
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
                val views = RemoteViews(context.packageName, R.layout.widget_tooler_power)
                val palette = ToolerWidgetRenderer.resolvePalette(context, "power")
                val showTemp = ToolerWidgetRenderer.getPowerShowTemp(context)
                val showVoltage = ToolerWidgetRenderer.getPowerShowVoltage(context)
                val showStatus = ToolerWidgetRenderer.getPowerShowStatus(context)

                val batteryIntent = context.registerReceiver(
                    null,
                    IntentFilter(Intent.ACTION_BATTERY_CHANGED)
                )
                val level = batteryIntent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
                val scale = batteryIntent?.getIntExtra(BatteryManager.EXTRA_SCALE, 100) ?: 100
                val percent = if (level >= 0 && scale > 0) {
                    ((level * 100f) / scale).toInt().coerceIn(0, 100)
                } else {
                    0
                }
                val statusInt = batteryIntent?.getIntExtra(BatteryManager.EXTRA_STATUS, -1) ?: -1
                val isCharging = statusInt == BatteryManager.BATTERY_STATUS_CHARGING ||
                    statusInt == BatteryManager.BATTERY_STATUS_FULL
                val tempTenths = batteryIntent?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, 0) ?: 0
                val tempC = tempTenths / 10.0
                val voltageMv = batteryIntent?.getIntExtra(BatteryManager.EXTRA_VOLTAGE, 0) ?: 0
                val voltageV = voltageMv / 1000.0
                val healthInt = batteryIntent?.getIntExtra(
                    BatteryManager.EXTRA_HEALTH,
                    BatteryManager.BATTERY_HEALTH_GOOD
                ) ?: BatteryManager.BATTERY_HEALTH_GOOD
                val healthLabel = when (healthInt) {
                    BatteryManager.BATTERY_HEALTH_OVERHEAT -> "Hot"
                    BatteryManager.BATTERY_HEALTH_DEAD -> "Poor"
                    BatteryManager.BATTERY_HEALTH_OVER_VOLTAGE -> "High V"
                    BatteryManager.BATTERY_HEALTH_COLD -> "Cold"
                    else -> "Good"
                }

                val accentColor = when {
                    isCharging -> Color.parseColor("#10B981")
                    percent <= 20 -> Color.parseColor("#EF4444")
                    percent <= 35 -> Color.parseColor("#F59E0B")
                    else -> palette.primary
                }
                val statusLabel = if (isCharging) "Charging" else healthLabel

                ToolerWidgetRenderer.applyCardStyle(
                    views = views,
                    fillId = R.id.widget_power_bg,
                    borderId = R.id.widget_power_border,
                    palette = palette
                )

                views.setImageViewResource(R.id.widget_power_icon, R.drawable.ic_widget_power)
                ToolerWidgetRenderer.applyShapeTint(views, R.id.widget_power_icon, accentColor)
                views.setTextColor(R.id.widget_power_title, palette.ink)

                views.setViewVisibility(
                    R.id.widget_power_status_container,
                    if (showStatus) android.view.View.VISIBLE else android.view.View.GONE
                )
                views.setTextViewText(R.id.widget_power_status, statusLabel)
                views.setTextColor(R.id.widget_power_status, accentColor)
                ToolerWidgetRenderer.applyBadgeStyle(
                    views = views,
                    fillId = R.id.widget_power_status_bg,
                    primaryColor = accentColor,
                    isDark = palette.isDark
                )

                val arcBmp = ToolerWidgetRenderer.renderBatteryHalfArcBitmap(
                    widthPx = 640,
                    heightPx = 380,
                    percent = percent,
                    isCharging = isCharging,
                    tempC = tempC,
                    palette = palette
                )
                ToolerWidgetRenderer.setCrispImageViewBitmap(views, R.id.widget_power_ring, arcBmp)
                views.setTextViewText(R.id.widget_power_percent, "$percent%")
                views.setTextColor(R.id.widget_power_percent, palette.ink)

                val showMetricsBar = showTemp || showVoltage
                views.setViewVisibility(
                    R.id.widget_power_metrics_container,
                    if (showMetricsBar) android.view.View.VISIBLE else android.view.View.GONE
                )
                if (showMetricsBar) {
                    ToolerWidgetRenderer.applyPillStyle(
                        views = views,
                        fillId = R.id.widget_power_metrics_bg,
                        borderId = R.id.widget_power_metrics_border,
                        fillColor = if (palette.isDark) Color.parseColor("#242733") else palette.bubbleBg,
                        borderColor = palette.border
                    )
                    val tempText = if (tempTenths > 0) String.format(Locale.US, "%.1f°C", tempC) else "--°C"
                    val voltText = if (voltageMv > 0) String.format(Locale.US, "%.2fV", voltageV) else "--V"
                    views.setViewVisibility(
                        R.id.widget_power_temp,
                        if (showTemp) android.view.View.VISIBLE else android.view.View.GONE
                    )
                    views.setViewVisibility(
                        R.id.widget_power_sep,
                        if (showTemp && showVoltage) android.view.View.VISIBLE else android.view.View.GONE
                    )
                    views.setViewVisibility(
                        R.id.widget_power_voltage,
                        if (showVoltage) android.view.View.VISIBLE else android.view.View.GONE
                    )
                    views.setTextViewText(R.id.widget_power_temp, tempText)
                    views.setTextColor(R.id.widget_power_temp, palette.ink)
                    views.setTextColor(R.id.widget_power_sep, ToolerWidgetRenderer.withAlpha(palette.ink, 160))
                    views.setTextViewText(R.id.widget_power_voltage, voltText)
                    views.setTextColor(R.id.widget_power_voltage, palette.ink)
                }

                val launchPi = ToolerWidgetRenderer.buildLaunchPendingIntent(context, "power", 710)
                views.setOnClickPendingIntent(R.id.widget_power_click_area, launchPi)

                appWidgetManager.updateAppWidget(appWidgetId, views)
            } catch (e: Throwable) {
                android.util.Log.e("ToolerPowerWidget", "Error updating power widget $appWidgetId: ${e.message}", e)
            }
        }
    }
}
