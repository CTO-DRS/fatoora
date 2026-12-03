package com.fatoora.fatoora

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.widget.RemoteViews

/// ودجت الشاشة الرئيسية لتطبيق فاتورة (بند 14).
///
/// ودجت يعرض ملخص اليوم (عدد الفواتير + المبيعات) ويفتح التطبيق عند النقر.
/// البيانات تُقرأ من SharedPreferences التي يكتبها التطبيق عبر MethodChannel.
class FatooraAppWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId)
        }
    }

    /// يُستدعى من التطبيق عبر MethodChannel لتحديث الودجت ببيانات اليوم.
    companion object {
        private const val PREFS_NAME = "fatoora_widget_prefs"
        private const val KEY_TODAY_COUNT = "today_count"
        private const val KEY_TODAY_SALES = "today_sales"

        /// يحدّث بيانات الودجت من التطبيق (يُستدعى عبر MethodChannel).
        fun updateWidgetData(context: Context, todayCount: Int, todaySales: String) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit()
                .putInt(KEY_TODAY_COUNT, todayCount)
                .putString(KEY_TODAY_SALES, todaySales)
                .apply()

            // إرسال تحديث لكل الودجتات.
            val appWidgetManager = AppWidgetManager.getInstance(context)
            val appWidgetIds = appWidgetManager.getAppWidgetIds(
                android.content.ComponentName(context, FatooraAppWidgetProvider::class.java)
            )
            for (appWidgetId in appWidgetIds) {
                updateAppWidgetStatic(context, appWidgetManager, appWidgetId, todayCount, todaySales)
            }
        }

        private fun updateAppWidgetStatic(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
            todayCount: Int,
            todaySales: String
        ) {
            val views = RemoteViews(context.packageName, R.layout.fatoora_widget)
            views.setTextViewText(
                R.id.widget_today_count,
                context.getString(R.string.widget_today_count_format, todayCount)
            )
            views.setTextViewText(
                R.id.widget_today_sales,
                context.getString(R.string.widget_today_sales_format, todaySales)
            )
            // النقر يفتح التطبيق.
            val intent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = android.app.PendingIntent.getActivity(
                context, 0, intent,
                android.app.PendingIntent.FLAG_IMMUTABLE or
                    android.app.PendingIntent.FLAG_UPDATE_CURRENT
            )
            views.setOnClickPendingIntent(R.id.widget_icon, pendingIntent)
            views.setOnClickPendingIntent(R.id.widget_title, pendingIntent)
            views.setOnClickPendingIntent(R.id.widget_today_count, pendingIntent)
            views.setOnClickPendingIntent(R.id.widget_today_sales, pendingIntent)
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }

    private fun updateAppWidget(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int
    ) {
        // اقرأ البيانات المحفوظة من التطبيق.
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val todayCount = prefs.getInt(KEY_TODAY_COUNT, 0)
        val todaySales = prefs.getString(KEY_TODAY_SALES, "0") ?: "0"
        updateAppWidgetStatic(context, appWidgetManager, appWidgetId, todayCount, todaySales)
    }
}
