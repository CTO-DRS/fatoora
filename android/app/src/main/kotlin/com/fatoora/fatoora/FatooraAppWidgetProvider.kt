package com.fatoora.fatoora

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/// ودجت الشاشة الرئيسية لتطبيق فاتورة (بند 14).
///
/// ودجت يعرض ملخص اليوم + الأسبوع + أعلى صنف ويفتح التطبيق عند النقر.
/// البيانات تُقرأ من SharedPreferences التي يكتبها التطبيق عبر MethodChannel.
/// منذ دفعة 48: يدعم بيانات الأسبوع + أعلى صنف.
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

    companion object {
        private const val PREFS_NAME = "fatoora_widget_prefs"
        private const val KEY_TODAY_COUNT = "today_count"
        private const val KEY_TODAY_SALES = "today_sales"
        private const val KEY_WEEK_SALES = "week_sales"
        private const val KEY_TOP_ITEM = "top_item"

        /// يحدّث بيانات الودجت من التطبيق (يُستدعى عبر MethodChannel).
        fun updateWidgetData(
            context: Context,
            todayCount: Int,
            todaySales: String,
            weekSales: String = "",
            topItem: String = ""
        ) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit()
                .putInt(KEY_TODAY_COUNT, todayCount)
                .putString(KEY_TODAY_SALES, todaySales)
                .putString(KEY_WEEK_SALES, weekSales)
                .putString(KEY_TOP_ITEM, topItem)
                .apply()

            // إرسال تحديث لكل الودجتات.
            val appWidgetManager = AppWidgetManager.getInstance(context)
            val appWidgetIds = appWidgetManager.getAppWidgetIds(
                ComponentName(context, FatooraAppWidgetProvider::class.java)
            )
            for (appWidgetId in appWidgetIds) {
                updateAppWidgetStatic(
                    context, appWidgetManager, appWidgetId,
                    todayCount, todaySales, weekSales, topItem
                )
            }
        }

        private fun updateAppWidgetStatic(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
            todayCount: Int,
            todaySales: String,
            weekSales: String,
            topItem: String
        ) {
            val views = RemoteViews(context.packageName, R.layout.fatoora_widget)
            // ملخص اليوم.
            views.setTextViewText(
                R.id.widget_today_count,
                context.getString(R.string.widget_today_count_format, todayCount)
            )
            views.setTextViewText(
                R.id.widget_today_sales,
                context.getString(R.string.widget_today_sales_format, todaySales)
            )
            // ملخص الأسبوع (على التخطيط العريض فقط إن وُجد).
            if (weekSales.isNotEmpty()) {
                setTextViewIfExists(views, R.id.widget_week_sales, weekSales + " ر.س")
            }
            // أعلى صنف.
            if (topItem.isNotEmpty()) {
                setTextViewIfExists(views, R.id.widget_top_item, topItem)
            }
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
            setClickPendingIntentIfExists(views, R.id.widget_week_sales, pendingIntent)
            setClickPendingIntentIfExists(views, R.id.widget_top_item, pendingIntent)
            setClickPendingIntentIfExists(views, R.id.widget_action_new, pendingIntent)
            setClickPendingIntentIfExists(views, R.id.widget_action_reports, pendingIntent)
            appWidgetManager.updateAppWidget(appWidgetId, views)
        }

        /// يحدّث النص إن كان العنصر موجوداً في التخطيط (آمن للتخطيطات المختلفة).
        private fun setTextViewIfExists(views: RemoteViews, viewId: Int, text: String) {
            try {
                views.setTextViewText(viewId, text)
            } catch (_: Exception) {
                // العنصر غير موجود في هذا التخطيط — تجاهل.
            }
        }

        /// يضبط النقر إن كان العنصر موجوداً.
        private fun setClickPendingIntentIfExists(
            views: RemoteViews, viewId: Int, pendingIntent: android.app.PendingIntent
        ) {
            try {
                views.setOnClickPendingIntent(viewId, pendingIntent)
            } catch (_: Exception) {
                // العنصر غير موجود — تجاهل.
            }
        }
    }

    private fun updateAppWidget(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int
    ) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val todayCount = prefs.getInt(KEY_TODAY_COUNT, 0)
        val todaySales = prefs.getString(KEY_TODAY_SALES, "0") ?: "0"
        val weekSales = prefs.getString(KEY_WEEK_SALES, "") ?: ""
        val topItem = prefs.getString(KEY_TOP_ITEM, "") ?: ""
        updateAppWidgetStatic(
            context, appWidgetManager, appWidgetId,
            todayCount, todaySales, weekSales, topItem
        )
    }
}
