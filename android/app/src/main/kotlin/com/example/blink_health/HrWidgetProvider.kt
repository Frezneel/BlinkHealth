package com.example.blink_health

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews

class HrWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        updateAllWidgets(context, appWidgetManager, appWidgetIds)
    }

    companion object {
        fun updateAllWidgets(
            context: Context,
            appWidgetManager: AppWidgetManager? = null,
            appWidgetIds: IntArray? = null
        ) {
            val manager = appWidgetManager ?: AppWidgetManager.getInstance(context)
            val ids = appWidgetIds ?: manager.getAppWidgetIds(
                ComponentName(context, HrWidgetProvider::class.java)
            )
            val prefs = context.getSharedPreferences("blink_health_widget", Context.MODE_PRIVATE)
            val bpm = prefs.getInt("bpm", -1)
            for (widgetId in ids) {
                val views = RemoteViews(context.packageName, R.layout.hr_widget)
                val text = if (bpm > 0) bpm.toString() else "--"
                views.setTextViewText(R.id.hr_widget_bpm, text)
                manager.updateAppWidget(widgetId, views)
            }
        }
    }
}
