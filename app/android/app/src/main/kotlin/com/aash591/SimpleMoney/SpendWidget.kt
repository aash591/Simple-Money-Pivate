package com.aash591.SimpleMoney

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Calendar

/**
 * A card with what was spent today, this week or this month, at any size
 * from 1x1 to 2x2. Dart counts
 * and formats the amounts; this only draws what it last sent.
 *
 * Kept easy on the battery: no update period, nothing runs to recount, and
 * the one alarm (to start a new day at zero) never wakes the phone.
 */
abstract class SpendWidget(
    private val period: String,
    private val label: Int,
) : CardWidget() {
    override fun onReceive(context: Context, intent: Intent) {
        // The midnight alarm: redraw every spending widget, then set the next.
        if (intent.action == SpendWidgets.newDayAction(context)) {
            SpendWidgets.redraw(context)
        } else {
            super.onReceive(context, intent)
        }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        draw(context, manager, ids)
        // This one is placed, so it can take the alarm without a search.
        SpendWidgets.scheduleNewDay(context, javaClass)
    }

    override fun onDisabled(context: Context) = SpendWidgets.scheduleNewDay(context)

    override fun draw(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val stored = SpendWidgets.preferences(context)
        // Once its period has ended, a figure is over: nothing has been
        // recorded in the new one, or Dart would have sent it.
        val ends = stored.getLong("${period}Ends", 0L)
        val amount = when {
            ends == 0L -> null
            System.currentTimeMillis() < ends -> stored.getString(period, null)
            else -> stored.getString("zero", null)
        } ?: "—"
        val title = context.getString(label)
        val darkName = lazy { wallpaperWantsDarkText(context) }
        for (id in ids) {
            val open = PendingIntent.getActivity(context, id,
                Intent(context, MainActivity::class.java)
                    .setAction("${context.packageName}.spend.$period")
                    .putExtra(SpendWidgets.EXTRA_PERIOD, period)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            manager.updateAppWidget(id, shapedCard(context, manager, id, LAYOUTS, darkName) { views ->
                text(R.id.spend_title, "subtle")
                text(R.id.spend_amount, "text")
                views.setTextViewText(R.id.spend_title, title)
                views.setTextViewText(R.id.spend_amount, amount)
                views.setOnClickPendingIntent(R.id.spend_widget, open)
            })
        }
    }

    private companion object {
        val LAYOUTS = CardLayouts(R.layout.spend_widget_large, R.layout.spend_widget_wide,
            R.layout.spend_widget_tall, R.layout.spend_widget_small)
    }
}

// One class per size: Android adds a widget at its provider's own size, so
// each size offered needs a provider. All of them can still be resized.
open class SpentTodayWidget : SpendWidget("today", R.string.widget_today_short)
class SpentTodayWideWidget : SpentTodayWidget()
class SpentTodaySmallWidget : SpentTodayWidget()
open class SpentWeekWidget : SpendWidget("week", R.string.widget_week_short)
class SpentWeekWideWidget : SpentWeekWidget()
class SpentWeekSmallWidget : SpentWeekWidget()
open class SpentMonthWidget : SpendWidget("month", R.string.widget_month_short)
class SpentMonthWideWidget : SpentMonthWidget()
class SpentMonthSmallWidget : SpentMonthWidget()

object SpendWidgets {
    const val EXTRA_PERIOD = "spend_period"
    private const val CHANNEL = "simple_money/widgets"
    private val fields = listOf("today", "week", "month", "zero")
    /** When each period ends, in epoch milliseconds, as Dart works it out. */
    private val ends = listOf("todayEnds", "weekEnds", "monthEnds")

    /** Every card widget, by the name Dart pins it by. */
    private val cards: Map<String, CardWidget> by lazy {
        mapOf(
            "today" to SpentTodayWidget(), "today_wide" to SpentTodayWideWidget(), "today_small" to SpentTodaySmallWidget(),
            "week" to SpentWeekWidget(), "week_wide" to SpentWeekWideWidget(), "week_small" to SpentWeekSmallWidget(),
            "month" to SpentMonthWidget(), "month_wide" to SpentMonthWideWidget(), "month_small" to SpentMonthSmallWidget(),
            "scan" to ScanCardWidget(), "scan_wide" to ScanCardWideWidget(), "scan_small" to ScanCardSmallWidget(),
            "entry" to AddEntryWidget(), "entry_wide" to AddEntryWideWidget(), "entry_small" to AddEntrySmallWidget(),
        )
    }
    private val spendProviders by lazy { cards.values.filterIsInstance<SpendWidget>() }
    internal val actionCards by lazy { cards.values.filterIsInstance<CardActionWidget>() }

    fun preferences(context: Context) =
        context.getSharedPreferences("spend_widgets", Context.MODE_PRIVATE)

    fun newDayAction(context: Context) = "${context.packageName}.SPEND_NEW_DAY"

    private fun placed(context: Context, provider: SpendWidget): IntArray =
        AppWidgetManager.getInstance(context)
            .getAppWidgetIds(ComponentName(context, provider.javaClass))

    fun redraw(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        var first: Class<*>? = null
        for (provider in spendProviders) {
            val ids = placed(context, provider)
            if (ids.isEmpty()) continue
            provider.draw(context, manager, ids)
            if (first == null) first = provider.javaClass
        }
        scheduleNewDay(context, first)
    }

    /**
     * One inexact, non-waking alarm just after midnight, only while a
     * spending widget is on the home screen. A sleeping phone gets it when it
     * next wakes, which is before anyone can see the widget. [receiver] is a
     * placed spending provider, or null when none is placed.
     */
    fun scheduleNewDay(
        context: Context,
        receiver: Class<*>? = spendProviders.firstOrNull { placed(context, it).isNotEmpty() }?.javaClass,
    ) {
        val alarms = context.getSystemService(AlarmManager::class.java) ?: return
        // Any spending provider can receive it; see SpendWidget.onReceive.
        fun newDay(cls: Class<*>) = PendingIntent.getBroadcast(context, 0,
            Intent(context, cls).setAction(newDayAction(context)),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        // The receiver is part of the intent's identity, so clear every one.
        for (other in spendProviders) alarms.cancel(newDay(other.javaClass))
        if (receiver == null) return
        val alarm = newDay(receiver)
        val midnight = Calendar.getInstance().apply {
            add(Calendar.DAY_OF_MONTH, 1)
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 1)
        }
        alarms.set(AlarmManager.RTC, midnight.timeInMillis, alarm)
    }

    private fun update(context: Context, data: Map<*, *>) {
        val stored = preferences(context)
        val theme = (data["theme"] as? Map<*, *>).orEmpty().entries.mapNotNull { (name, value) ->
            // Colours arrive as unsigned 32 bits, so as a Long on this side.
            val number = (value as? Number)?.toInt() ?: return@mapNotNull null
            (name as String) to number
        }
        val sameTheme = theme.all { (name, value) -> stored.contains(name) && stored.getInt(name, 0) == value }
        fun end(name: String) = (data[name] as? Number)?.toLong() ?: 0L
        if (sameTheme &&
            fields.all { stored.getString(it, null) == data[it] as? String } &&
            ends.all { stored.getLong(it, 0L) == end(it) }) return
        val editor = stored.edit()
        for (field in fields) editor.putString(field, data[field] as? String)
        for (name in ends) editor.putLong(name, end(name))
        for ((name, value) in theme) editor.putInt(name, value)
        editor.apply()
        redraw(context)
        // The button cards only change with the theme.
        if (!sameTheme) refreshQuickActionWidgets(context)
    }

    /** Android's own "add to home screen" prompt; false where there is none. */
    private fun pin(context: Context, kind: String?): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val provider = cards[kind]?.javaClass ?: return false
        val manager = AppWidgetManager.getInstance(context)
        if (!manager.isRequestPinAppWidgetSupported) return false
        return try {
            manager.requestPinAppWidget(ComponentName(context, provider), null, null)
        } catch (_: Exception) { false }
    }

    /** [takeTap] hands over the period of the widget that opened the app, once. */
    fun attach(context: Context, engine: FlutterEngine, takeTap: () -> String? = { null }): MethodChannel {
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    (call.arguments as? Map<*, *>)?.let { update(context.applicationContext, it) }
                    result.success(null)
                }
                "pin" -> result.success(pin(context, call.arguments as? String))
                "takeSpendTap" -> result.success(takeTap())
                else -> result.notImplemented()
            }
        }
        return channel
    }
}
