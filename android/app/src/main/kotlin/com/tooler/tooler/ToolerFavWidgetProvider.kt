package com.tooler.tooler

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.os.Bundle
import android.widget.RemoteViews

class ToolerFavWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            updateWidget(context, appWidgetManager, appWidgetId)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        updateWidget(context, appWidgetManager, appWidgetId)
    }

    companion object {
        fun updateAllWidgets(context: Context) {
            val mgr = AppWidgetManager.getInstance(context)
            val ids = mgr.getAppWidgetIds(
                ComponentName(context, ToolerFavWidgetProvider::class.java)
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
                val views = RemoteViews(context.packageName, R.layout.widget_tooler_1x1)
                val palette = ToolerWidgetRenderer.resolvePalette(context, "1x1")
                val favToolId = ToolerWidgetRenderer.getFavoriteToolId(context)

                // Crisp 480x480 lossless PNG 1x1 Squircle (tiny Binder payload, razor-sharp edges)
                val iconBmp = ToolerWidgetRenderer.renderToolButtonBitmap(
                    toolId = favToolId,
                    sizePx = 480,
                    palette = palette,
                    isStandalone1x1 = true
                )
                ToolerWidgetRenderer.setCrispImageViewBitmap(views, R.id.widget_1x1_icon, iconBmp)

                // Direct Home Screen Floating Hover Overlay Launch
                views.setOnClickPendingIntent(
                    R.id.widget_1x1_icon,
                    ToolerWidgetRenderer.buildLaunchPendingIntent(context, favToolId, 201)
                )

                appWidgetManager.updateAppWidget(appWidgetId, views)
            } catch (e: Throwable) {
                android.util.Log.e("ToolerFavWidget", "Error updating 1x1 widget $appWidgetId: ${e.message}", e)
            }
        }
    }
}
