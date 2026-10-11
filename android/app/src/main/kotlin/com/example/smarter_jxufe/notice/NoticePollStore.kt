package com.example.smarter_jxufe.notice

import android.content.Context

/**
 * 学习通通知轮询的本地存储（SharedPreferences，**跨 isolate 可用**）。
 *
 * 为什么不放 Hive：后台那趟检查跑在独立的 FlutterEngine（另一个 isolate），
 * 与主 isolate 同时打开同一个 Hive box 会有写冲突风险（同 `HomeWidgetStore` 的
 * 注释与 AGENTS.md §10.1）。
 *
 * 三类内容：
 * - **偏好镜像**（开关 / 间隔分钟）：真身在 Dart 侧 Hive `chaoxingPrefs.noticePush`，
 *   这里只是给后台 isolate 看的那一份（由 `configure` 写入）；
 * - **运行状态 JSON**（已推账本 / 上次检查时刻 / 冷却）：由后台 isolate 写回，
 *   设置页只是读出来显示；
 * - **认证快照不在这里**：直接复用桌面小组件那份 `smarter_home_widget` 的 `auth`
 *   键（`HomeWidgetStore.readAuth`）—— 同一份凭据在磁盘上只存一处。
 */
object NoticePollStore {
    private const val PREFS = "smarter_notice_poll"
    private const val KEY_ENABLED = "enabled"
    private const val KEY_INTERVAL = "intervalMinutes"
    private const val KEY_STATE = "state"

    fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** 开关（默认关：后台轮询要花请求额度与电量，必须用户明确开启）。 */
    fun readEnabled(context: Context): Boolean =
        prefs(context).getBoolean(KEY_ENABLED, false)

    /** 检查间隔分钟（默认 15 = JobScheduler 周期下限）。 */
    fun readInterval(context: Context): Int = prefs(context).getInt(KEY_INTERVAL, 15)

    fun writeConfig(context: Context, enabled: Boolean, intervalMinutes: Int) {
        prefs(context).edit()
            .putBoolean(KEY_ENABLED, enabled)
            .putInt(KEY_INTERVAL, intervalMinutes)
            .apply()
    }

    /** 运行状态 JSON（空串 = 还没跑过）。 */
    fun readState(context: Context): String = prefs(context).getString(KEY_STATE, "") ?: ""

    fun writeState(context: Context, json: String) {
        prefs(context).edit().putString(KEY_STATE, json).apply()
    }
}
