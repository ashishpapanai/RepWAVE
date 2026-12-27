package io.github.ashishpapanai.repwave.wear

import android.content.Context
import androidx.wear.watchface.complications.data.ComplicationData
import androidx.wear.watchface.complications.data.ComplicationType
import androidx.wear.watchface.complications.data.LongTextComplicationData
import androidx.wear.watchface.complications.data.PlainComplicationText
import androidx.wear.watchface.complications.data.ShortTextComplicationData
import androidx.wear.watchface.complications.datasource.ComplicationRequest
import androidx.wear.watchface.complications.datasource.SuspendingComplicationDataSourceService
import org.json.JSONArray
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.TemporalAdjusters
import java.time.DayOfWeek
import java.time.Instant

/** Complication: training streak (days in a row) and sets this week, from the sets saved on this watch. */
class StreakComplication : SuspendingComplicationDataSourceService() {
    private fun stats(): Pair<Int, Int> {
        val sets = JSONArray(getSharedPreferences("repwave", Context.MODE_PRIVATE).getString("sets", "[]"))
        val zone = ZoneId.systemDefault()
        val days = (0 until sets.length()).mapNotNull { runCatching { Instant.parse(sets.getJSONObject(it).getString("timestamp")).atZone(zone).toLocalDate() }.getOrNull() }
        val trained = days.toSet()
        var d = LocalDate.now(zone); if (d !in trained) d = d.minusDays(1)
        var streak = 0; while (d in trained) { streak++; d = d.minusDays(1) }
        val monday = LocalDate.now(zone).with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
        return streak to days.count { !it.isBefore(monday) }
    }

    private fun data(type: ComplicationType, streak: Int, week: Int): ComplicationData? = when (type) {
        ComplicationType.SHORT_TEXT -> ShortTextComplicationData.Builder(PlainComplicationText.Builder("🔥$streak").build(),
            PlainComplicationText.Builder("RepWave streak $streak days").build()).setTitle(PlainComplicationText.Builder("$week sets").build()).build()
        ComplicationType.LONG_TEXT -> LongTextComplicationData.Builder(PlainComplicationText.Builder("🔥 $streak-day streak · $week sets this week").build(),
            PlainComplicationText.Builder("RepWave").build()).build()
        else -> null
    }

    override suspend fun onComplicationRequest(request: ComplicationRequest): ComplicationData? {
        val (s, w) = stats(); return data(request.complicationType, s, w)
    }
    override fun getPreviewData(type: ComplicationType): ComplicationData? = data(type, 3, 18)
}
