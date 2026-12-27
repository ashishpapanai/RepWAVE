package dev.repwave.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.widget.RemoteViews
import com.getcapacitor.JSObject
import com.getcapacitor.Plugin
import com.getcapacitor.PluginCall
import com.getcapacitor.PluginMethod
import com.getcapacitor.annotation.CapacitorPlugin

/** Home screen widget: readiness (or streak), what's ready, and this week. Data comes from the app. */
class RepWaveWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = render(context, manager, ids)

    companion object {
        fun refresh(context: Context) {
            val m = AppWidgetManager.getInstance(context)
            render(context, m, m.getAppWidgetIds(ComponentName(context, RepWaveWidget::class.java)))
        }
        private fun render(context: Context, manager: AppWidgetManager, ids: IntArray) {
            val p = context.getSharedPreferences("repwave.widget", Context.MODE_PRIVATE)
            val ready = p.getInt("readiness", -1)
            val streak = p.getInt("streak", 0)
            val v = RemoteViews(context.packageName, R.layout.repwave_widget)
            v.setTextViewText(R.id.streak, if (streak > 0) "🔥 $streak" else "")
            v.setTextViewText(R.id.big, if (ready >= 0) "$ready% ready" else if (streak > 0) "$streak-day streak" else "Let's train")
            v.setTextViewText(R.id.focus, p.getString("focus", "Open RepWave to plan today"))
            v.setTextViewText(R.id.week, "${p.getInt("weekSessions", 0)} sessions · ${p.getInt("weekSets", 0)} sets this week")
            context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
                v.setOnClickPendingIntent(R.id.root, PendingIntent.getActivity(context, 0, it, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            }
            manager.updateAppWidget(ids, v)
        }
    }
}

@CapacitorPlugin(name = "RepWaveWidget")
class RepWaveWidgetPlugin : Plugin() {
    @PluginMethod
    fun update(call: PluginCall) {
        context.getSharedPreferences("repwave.widget", Context.MODE_PRIVATE).edit()
            .putInt("readiness", call.getInt("readiness") ?: -1)
            .putInt("streak", call.getInt("streak") ?: 0)
            .putInt("weekSessions", call.getInt("weekSessions") ?: 0)
            .putInt("weekSets", call.getInt("weekSets") ?: 0)
            .putString("focus", call.getString("focus") ?: "")
            .apply()
        RepWaveWidget.refresh(context)
        call.resolve(JSObject())
    }
}
