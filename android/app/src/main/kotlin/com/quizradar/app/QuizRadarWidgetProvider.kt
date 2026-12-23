package com.quizradar.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Pure native Celestial Observatory home-screen widget (Solar Dawn in light
 * mode, Obsidian Night in dark mode). Renders only privacy-safe next-class and
 * upcoming assessment headlines — zero grades, emails, or credentials.
 */
class QuizRadarWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (appWidgetId in appWidgetIds) {
            updateOne(context, appWidgetManager, appWidgetId)
        }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle,
    ) {
        updateOne(context, appWidgetManager, appWidgetId)
    }

    private fun updateOne(
        context: Context,
        manager: AppWidgetManager,
        appWidgetId: Int,
    ) {
        val views = RemoteViews(context.packageName, R.layout.quizradar_widget)

        val dateLabel = SimpleDateFormat("EEE d MMM", Locale.getDefault()).format(Date())
        views.setTextViewText(R.id.widget_date, dateLabel)

        val launchIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingIntent = PendingIntent.getActivity(
            context,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        views.setOnClickPendingIntent(R.id.widget_root, pendingIntent)

        val raw = context.getSharedPreferences(WidgetBridge.PREFS_NAME, Context.MODE_PRIVATE)
            .getString(WidgetBridge.KEY_SUMMARY_JSON, null)

        val json = try {
            if (raw.isNullOrBlank()) null else JSONObject(raw)
        } catch (_: Throwable) {
            null
        }

        val state = json?.optString("state", "unconfigured") ?: "unconfigured"
        val nextClass = json?.optJSONObject("nextClass")
        val assessments = json?.optJSONArray("nextAssessments") ?: JSONArray()

        if (state == "unconfigured" || (state == "empty_day" && nextClass == null && assessments.length() == 0)) {
            val isUnconfigured = state == "unconfigured"
            views.setViewVisibility(R.id.widget_empty_box, View.VISIBLE)
            views.setViewVisibility(R.id.widget_content_box, View.GONE)
            val headline = if (isUnconfigured) "No schedule yet" else "All clear today"
            val subtext = if (isUnconfigured) {
                "Tap to import a timetable or connect Moodle."
            } else {
                "Tap to view your week in QuizRadar."
            }
            views.setTextViewText(R.id.widget_empty_title, headline)
            views.setTextViewText(R.id.widget_empty_subtitle, subtext)
            views.setContentDescription(R.id.widget_root, "QuizRadar. $headline. $subtext")
            manager.updateAppWidget(appWidgetId, views)
            return
        }

        views.setViewVisibility(R.id.widget_empty_box, View.GONE)
        views.setViewVisibility(R.id.widget_content_box, View.VISIBLE)

        val descParts = mutableListOf("QuizRadar, $dateLabel.")
        if (nextClass != null) {
            views.setViewVisibility(R.id.widget_next_class_row, View.VISIBLE)
            views.setViewVisibility(R.id.widget_no_more_classes, View.GONE)

            val courseName = nextClass.optString("courseName", "Class")
            val timeRange = nextClass.optString("timeRange", "—")
            val room = nextClass.optString("room", "—").ifBlank { "—" }
            val dayLabel = nextClass.optString("dayLabel", "Today")
            val colorHex = nextClass.optString("colorHex", "")

            val meta = if (dayLabel.equals("Today", ignoreCase = true) || dayLabel.isBlank()) {
                "$timeRange · $room"
            } else {
                "$dayLabel · $timeRange · $room"
            }

            views.setTextViewText(R.id.widget_class_name, courseName)
            views.setTextViewText(R.id.widget_class_meta, meta)
            views.setInt(
                R.id.widget_class_bar,
                "setColorFilter",
                parseColorOrAccent(context, colorHex),
            )
            descParts.add("Next class: $courseName, $meta.")
        } else {
            views.setViewVisibility(R.id.widget_next_class_row, View.GONE)
            views.setViewVisibility(R.id.widget_no_more_classes, View.VISIBLE)
            descParts.add("No more classes today.")
        }

        val count = assessments.length()
        val minHeightDp = manager.getAppWidgetOptions(appWidgetId)
            .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 140)
        val allowSecondRow = minHeightDp >= 130
        views.setViewVisibility(R.id.widget_divider, if (count > 0) View.VISIBLE else View.GONE)

        bindAssessmentRow(
            context = context,
            views = views,
            item = if (count >= 1) assessments.optJSONObject(0) else null,
            rowId = R.id.widget_assess_row_1,
            dotId = R.id.widget_assess_dot_1,
            titleId = R.id.widget_assess_title_1,
            dueId = R.id.widget_assess_due_1,
            descParts = descParts,
        )
        bindAssessmentRow(
            context = context,
            views = views,
            item = if (allowSecondRow && count >= 2) assessments.optJSONObject(1) else null,
            rowId = R.id.widget_assess_row_2,
            dotId = R.id.widget_assess_dot_2,
            titleId = R.id.widget_assess_title_2,
            dueId = R.id.widget_assess_due_2,
            descParts = descParts,
        )

        views.setContentDescription(R.id.widget_root, descParts.joinToString(" "))
        manager.updateAppWidget(appWidgetId, views)
    }

    private fun bindAssessmentRow(
        context: Context,
        views: RemoteViews,
        item: JSONObject?,
        rowId: Int,
        dotId: Int,
        titleId: Int,
        dueId: Int,
        descParts: MutableList<String>,
    ) {
        if (item == null) {
            views.setViewVisibility(rowId, View.GONE)
            return
        }
        views.setViewVisibility(rowId, View.VISIBLE)
        val title = item.optString("title", "Assessment")
        val due = item.optString("dueLabel", "—").ifBlank { "—" }
        val urgency = item.optString("urgency", "accent")
        val color = urgencyColor(context, urgency)

        views.setTextViewText(titleId, title)
        views.setTextViewText(dueId, due)
        views.setTextColor(
            dueId,
            if (due == "—") context.getColor(R.color.widget_ink_muted) else color,
        )
        views.setInt(dotId, "setColorFilter", color)
        descParts.add("Upcoming: $title, $due.")
    }

    private fun urgencyColor(context: Context, urgency: String): Int {
        val resId = when (urgency) {
            "critical" -> R.color.widget_critical
            "high" -> R.color.widget_high
            "calm" -> R.color.widget_calm
            else -> R.color.widget_accent
        }
        return context.getColor(resId)
    }

    private fun parseColorOrAccent(context: Context, hex: String): Int {
        if (hex.startsWith("#") && (hex.length == 7 || hex.length == 9)) {
            try {
                return Color.parseColor(hex)
            } catch (_: Throwable) {
            }
        }
        return context.getColor(R.color.widget_accent)
    }
}
