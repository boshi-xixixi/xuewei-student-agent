package io.github.boshi_xixixi.xuewei

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent

/**
 * 学委「今日学习」桌面小组件。
 *
 * 只读取 Flutter 写入 HomeWidgetPreferences 的摘要，不访问网络和令牌。
 * 课程区域打开周课表，待办区域打开待办列表，其他空白区域默认打开 App。
 */
class XueweiTodayWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        val data = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        for (widgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.widget_today)
            views.setTextViewText(
                R.id.widget_course_title,
                data.getString(KEY_COURSE_TITLE, "今天的课表") ?: "今天的课表",
            )
            views.setTextViewText(
                R.id.widget_course_meta,
                data.getString(KEY_COURSE_META, "点我查看课程安排")
                    ?: "点我查看课程安排",
            )
            views.setTextViewText(
                R.id.widget_todo_title,
                data.getString(KEY_TODO_TITLE, "还没有待办") ?: "还没有待办",
            )
            views.setTextViewText(
                R.id.widget_todo_meta,
                data.getString(KEY_TODO_META, "点我看看要做什么")
                    ?: "点我看看要做什么",
            )

            views.setOnClickPendingIntent(
                R.id.widget_course_area,
                launchIntent(context, "courses"),
            )
            views.setOnClickPendingIntent(
                R.id.widget_todo_area,
                launchIntent(context, "todos"),
            )
            views.setOnClickPendingIntent(
                R.id.widget_header,
                launchIntent(context, "assistant"),
            )
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    /**
     * 使用 home_widget 约定的 LAUNCH action 打开 MainActivity，
     * Flutter 侧通过 URI 解析后跳到对应页面。
     */
    private fun launchIntent(context: Context, destination: String): PendingIntent {
        val uri = Uri.parse("xuewei://$destination")
        return HomeWidgetLaunchIntent.getActivity(
            context,
            MainActivity::class.java,
            uri,
        )
    }

    private companion object {
        const val PREFS_NAME = "HomeWidgetPreferences"
        const val KEY_COURSE_TITLE = "widget_course_title"
        const val KEY_COURSE_META = "widget_course_meta"
        const val KEY_TODO_TITLE = "widget_todo_title"
        const val KEY_TODO_META = "widget_todo_meta"
    }
}
