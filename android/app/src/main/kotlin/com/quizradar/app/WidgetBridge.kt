package com.quizradar.app

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Persists privacy-safe widget summary JSON into private SharedPreferences and
 * triggers an immediate AppWidgetProvider refresh.
 */
class WidgetBridge(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "com.quizradar.app/widget"
        const val PREFS_NAME = "quizradar_widget_prefs"
        const val KEY_SUMMARY_JSON = "summary_json"
    }

    private val channel = MethodChannel(messenger, CHANNEL)
    private var lastPayload: String? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "updateWidget" -> {
                val payload = call.argument<String>("payload")
                if (payload == null) {
                    result.error("INVALID_ARGS", "payload is required", null)
                    return
                }
                val current = lastPayload
                if (current != null && payload == current) {
                    result.success(null)
                    return
                }
                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                if (current == null) {
                    val persisted = prefs.getString(KEY_SUMMARY_JSON, null)
                    if (persisted != null) {
                        lastPayload = persisted
                        if (payload == persisted) {
                            result.success(null)
                            return
                        }
                    }
                }
                lastPayload = payload
                prefs.edit()
                    .putString(KEY_SUMMARY_JSON, payload)
                    .apply()
                requestWidgetRefresh()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun dispose() {
        lastPayload = null
        channel.setMethodCallHandler(null)
    }

    private fun requestWidgetRefresh() {
        val manager = AppWidgetManager.getInstance(context)
        val component = ComponentName(context, QuizRadarWidgetProvider::class.java)
        val ids = manager.getAppWidgetIds(component)
        if (ids.isEmpty()) return
        val intent = Intent(context, QuizRadarWidgetProvider::class.java).apply {
            action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
            putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
        }
        context.sendBroadcast(intent)
    }
}
