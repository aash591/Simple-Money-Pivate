package com.aash591.SimpleMoney

import android.app.WallpaperColors
import android.app.WallpaperManager
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews

/**
 * The sizes a card widget is drawn at: 1x1, 2x1 (wide), 1x2 (tall) and 2x2.
 * The one-row sizes carry the app's name underneath.
 */
internal enum class WidgetShape(val named: Boolean) { SMALL(true), WIDE(true), TALL(false), LARGE(false) }

/** A card widget's layout for each [WidgetShape]. */
internal class CardLayouts(private val large: Int, private val wide: Int, private val tall: Int, private val small: Int) {
    fun of(shape: WidgetShape) = when (shape) {
        WidgetShape.LARGE -> large
        WidgetShape.WIDE -> wide
        WidgetShape.TALL -> tall
        WidgetShape.SMALL -> small
    }
}

/** A widget drawn as a card at any size, redrawn on resize where Android doesn't switch on its own. */
abstract class CardWidget : AppWidgetProvider() {
    internal abstract fun draw(context: Context, manager: AppWidgetManager, ids: IntArray)

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        // Android 12 and later switch sizes on their own.
        if (Build.VERSION.SDK_INT < 31) draw(context, manager, intArrayOf(id))
    }
}

/**
 * [shapedViews] for a card: each shape's layout from [layouts], painted as a
 * card, then finished by [fill]. Pass one [darkName] across a redraw so the
 * wallpaper is asked about once.
 */
internal fun shapedCard(
    context: Context,
    manager: AppWidgetManager,
    id: Int,
    layouts: CardLayouts,
    darkName: Lazy<Boolean>,
    fill: WidgetPaint.(RemoteViews) -> Unit,
): RemoteViews = shapedViews(manager, id) { shape ->
    RemoteViews(context.packageName, layouts.of(shape)).also { views ->
        WidgetPaint(context, views).run {
            card(if (shape.named) darkName.value else null)
            fill(views)
        }
    }
}

/** Whether the wallpaper calls for dark text, as icon names use. */
internal fun wallpaperWantsDarkText(context: Context) = Build.VERSION.SDK_INT >= 31 && try {
    val colours = WallpaperManager.getInstance(context).getWallpaperColors(WallpaperManager.FLAG_SYSTEM)
    colours != null && colours.colorHints and WallpaperColors.HINT_SUPPORTS_DARK_TEXT != 0
} catch (_: Exception) { false }

/** Wider or taller than this (in dp) counts as two cells. */
private const val TWO_CELLS = 115f

/**
 * The widget drawn for every size it can take. From Android 12 the launcher
 * holds all four and switches as it is resized, with nothing run here;
 * earlier, the one for its current size is picked, and picked again when
 * the size changes (see onAppWidgetOptionsChanged).
 */
internal fun shapedViews(manager: AppWidgetManager, id: Int, build: (WidgetShape) -> RemoteViews): RemoteViews {
    if (Build.VERSION.SDK_INT >= 31) {
        return RemoteViews(mapOf(
            SizeF(1f, 1f) to build(WidgetShape.SMALL),
            SizeF(TWO_CELLS, 1f) to build(WidgetShape.WIDE),
            SizeF(1f, TWO_CELLS) to build(WidgetShape.TALL),
            SizeF(TWO_CELLS, TWO_CELLS) to build(WidgetShape.LARGE)))
    }
    val options = manager.getAppWidgetOptions(id)
    // Portrait sizes; zero before the launcher has said, read as 2x2.
    val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH).takeIf { it > 0 } ?: 200
    val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT).takeIf { it > 0 } ?: 200
    val wide = width >= TWO_CELLS
    val tall = height >= TWO_CELLS
    return build(when {
        wide && tall -> WidgetShape.LARGE
        wide -> WidgetShape.WIDE
        tall -> WidgetShape.TALL
        else -> WidgetShape.SMALL
    })
}

/**
 * Paints a card widget in the app's theme, as Dart last sent it. Before it
 * has, the layout's own colours stand.
 */
internal class WidgetPaint(private val context: Context, private val views: RemoteViews) {
    private val theme = SpendWidgets.preferences(context)
    // The application's configuration is the phone's; an activity's may
    // carry the light or dark picked in the app.
    private val night = context.applicationContext.resources.configuration.uiMode and
        Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES

    // From Android 12 the launcher holds both colours and switches with the
    // phone on its own. Earlier, the current mode's is used until a redraw.
    private fun colour(id: Int, method: String, name: String) {
        if (!theme.contains("day_$name") || !theme.contains("night_$name")) return
        val day = theme.getInt("day_$name", 0)
        val dark = theme.getInt("night_$name", 0)
        if (Build.VERSION.SDK_INT >= 31) {
            views.setColorInt(id, method, day, dark)
        } else {
            views.setInt(id, method, if (night) dark else day)
        }
    }

    fun text(id: Int, name: String) = colour(id, "setTextColor", name)

    fun tint(id: Int, name: String) = colour(id, "setColorFilter", name)

    /**
     * What every card shares: its surface, edge and accent touches. With
     * [darkName] set, the app's name shows underneath, dark or light.
     */
    fun card(darkName: Boolean?) {
        tint(R.id.widget_fill, "surface")
        tint(R.id.widget_rim, "rim")
        tint(R.id.widget_mark, "accent")
        tint(R.id.widget_soft, "soft")
        tint(R.id.widget_icon, "accentText")
        if (darkName != null) {
            views.setViewVisibility(R.id.widget_name_light, if (darkName) View.GONE else View.VISIBLE)
            views.setViewVisibility(R.id.widget_name_dark, if (darkName) View.VISIBLE else View.GONE)
        }
    }
}
