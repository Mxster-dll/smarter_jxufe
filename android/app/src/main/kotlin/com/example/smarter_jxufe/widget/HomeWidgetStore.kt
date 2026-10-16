package com.example.smarter_jxufe.widget

import android.content.Context

/**
 * 桌面小组件本地存储（SharedPreferences，进程安全、跨 Flutter isolate 可用）。
 *
 * 三类内容：
 * - 每个指标一份快照 JSON（Flutter 侧算好，原生只渲染）；
 * - 后台刷新所需的最小认证快照（学号 / 密码 / TGC / JSESSIONID / 房间号 / GUID / 入学年）；
 * - 待处理路由（点小组件唤起 App 时写入，Flutter 取一次即清）。
 *
 * 2026-10-11 又加了两份「通知与预警」的内容（见 §51）：
 * - **偏好镜像**（电费模式 / 阈值 / 网费提前天数 / 手动到期日 / 三个开关）；
 * - **预警账本**（余量历史 + 已提醒标记 + 成绩课程集合）。
 * 两者都放在**同一个 SharedPreferences 文件**里：背景 isolate 不碰 Hive，
 * 而预警本来就搭现成的小组件后台那趟跑。
 *
 * 之所以不用 Hive：后台刷新跑在独立的 FlutterEngine（另一个 isolate），
 * 与主 isolate 同时打开同一个 Hive box 会有写冲突风险。
 */
object HomeWidgetStore {
    private const val PREFS = "smarter_home_widget"
    private const val KEY_AUTH = "auth"
    private const val KEY_PENDING_ROUTE = "pending_route"

    /** 「通知与预警」的偏好镜像（JSON；真身在 Dart 侧 Hive `alertsPrefs`）。 */
    private const val KEY_ALERT_PREFS = "alert_prefs"

    /** 「通知与预警」的账本（JSON；由后台 isolate 与桌面端各自写回）。 */
    private const val KEY_ALERT_STATE = "alert_state"

    fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun snapshotKey(metric: String) = "snapshot_$metric"

    fun readSnapshot(context: Context, metric: String): String? =
        prefs(context).getString(snapshotKey(metric), null)

    fun writeSnapshot(context: Context, metric: String, json: String) {
        prefs(context).edit().putString(snapshotKey(metric), json).apply()
    }

    fun readAuth(context: Context): String = prefs(context).getString(KEY_AUTH, "") ?: ""

    fun writeAuth(context: Context, json: String) {
        prefs(context).edit().putString(KEY_AUTH, json).apply()
    }

    /** 预警偏好镜像（空串 = 还没镜像过 → Dart 侧回落默认值）。 */
    fun readAlertPrefs(context: Context): String =
        prefs(context).getString(KEY_ALERT_PREFS, "") ?: ""

    fun writeAlertPrefs(context: Context, json: String) {
        prefs(context).edit().putString(KEY_ALERT_PREFS, json).apply()
    }

    /** 预警账本（空串 = 还没跑过）。 */
    fun readAlertState(context: Context): String =
        prefs(context).getString(KEY_ALERT_STATE, "") ?: ""

    fun writeAlertState(context: Context, json: String) {
        prefs(context).edit().putString(KEY_ALERT_STATE, json).apply()
    }

    fun setPendingRoute(context: Context, route: String) {
        prefs(context).edit().putString(KEY_PENDING_ROUTE, route).apply()
    }

    /** 取出待处理路由并清空（保证只消费一次）。 */
    fun consumePendingRoute(context: Context): String? {
        val route = prefs(context).getString(KEY_PENDING_ROUTE, null)
        if (route != null) prefs(context).edit().remove(KEY_PENDING_ROUTE).apply()
        return route
    }

    /** 退出登录等场景：清空全部（避免桌面残留上一个账号的数据）。 */
    fun clearAll(context: Context) {
        prefs(context).edit().clear().apply()
    }
}
