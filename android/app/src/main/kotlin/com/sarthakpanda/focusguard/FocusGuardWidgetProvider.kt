package com.sarthakpanda.focusguard

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class FocusGuardWidgetProvider : AppWidgetProvider() {
    companion object {
        const val ACTION_REFRESH = "com.sarthakpanda.focusguard.WIDGET_REFRESH"

        fun updateAllWidgets(context: Context) {
            val mgr = AppWidgetManager.getInstance(context)
            val ids = mgr.getAppWidgetIds(ComponentName(context, FocusGuardWidgetProvider::class.java))
            if (ids.isEmpty()) return
            for (id in ids) {
                updateWidget(context, mgr, id)
            }
        }

        private fun formatDuration(totalSeconds: Int): String {
            val safe = totalSeconds.coerceAtLeast(0)
            val h = safe / 3600
            val m = (safe % 3600) / 60
            return if (h > 0) "${h}h ${m}m" else "${m}m"
        }

        private fun formatLimit(minutes: Int): String {
            val h = minutes / 60
            val m = minutes % 60
            return when {
                h > 0 && m > 0 -> "${h}h ${m}m"
                h > 0 -> "${h}h"
                else -> "${m}m"
            }
        }

        private fun updateWidget(context: Context, mgr: AppWidgetManager, widgetId: Int) {
            val views = RemoteViews(context.packageName, R.layout.focus_guard_widget)

            val prefs = BlocklistStore.prefs(context)
            val limitMinutes = prefs.getInt("daily_limit_minutes", 360).coerceIn(30, 720)
            val limitSeconds = limitMinutes * 60

            val todaySeconds = try {
                if (UsageTrackingHelper.hasUsageStatsPermission(context)) {
                    UsageTrackingHelper.getDashboardSummary(context, 6, null)
                        .optInt("todayTotalSeconds", 0)
                } else {
                    0
                }
            } catch (_: Exception) {
                0
            }

            val pct = ((todaySeconds.toFloat() / limitSeconds.coerceAtLeast(1)) * 100f)
                .toInt()
                .coerceIn(0, 100)

            val isFocusActive = prefs.getBoolean("focus_active", false)
            val isFocusPaused = prefs.getBoolean("focus_paused", false)

            views.setTextViewText(R.id.widget_time, formatDuration(todaySeconds))
            views.setTextViewText(R.id.widget_subtitle, "of ${formatLimit(limitMinutes)} limit · $pct%")
            views.setProgressBar(R.id.widget_progress, 100, pct, false)

            when {
                isFocusActive && isFocusPaused -> {
                    views.setTextViewText(R.id.widget_status, "● Paused")
                    views.setTextColor(R.id.widget_status, Color.parseColor("#FBBF24"))
                    views.setTextViewText(R.id.widget_focus_btn, "Open Focus")
                }
                isFocusActive -> {
                    views.setTextViewText(R.id.widget_status, "● Focus On")
                    views.setTextColor(R.id.widget_status, Color.parseColor("#FF8A1F"))
                    views.setTextViewText(R.id.widget_focus_btn, "View Focus")
                }
                else -> {
                    views.setTextViewText(R.id.widget_status, "● Tracking")
                    views.setTextColor(R.id.widget_status, Color.parseColor("#34D399"))
                    views.setTextViewText(R.id.widget_focus_btn, "Start Focus")
                }
            }

            val timeLabel = SimpleDateFormat("h:mm a", Locale.getDefault()).format(Date())
            views.setTextViewText(R.id.widget_updated, "Updated $timeLabel")

            // Open app on root or button tap
            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            val openPending = PendingIntent.getActivity(
                context,
                1001,
                openIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_root, openPending)
            views.setOnClickPendingIntent(R.id.widget_focus_btn, openPending)

            // Refresh tap
            val refreshIntent = Intent(context, FocusGuardWidgetProvider::class.java).apply {
                action = ACTION_REFRESH
            }
            val refreshPending = PendingIntent.getBroadcast(
                context,
                1002,
                refreshIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_refresh, refreshPending)

            mgr.updateAppWidget(widgetId, views)
        }
    }

    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        for (id in appWidgetIds) {
            updateWidget(context, appWidgetManager, id)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_REFRESH) {
            updateAllWidgets(context)
        }
    }
}
