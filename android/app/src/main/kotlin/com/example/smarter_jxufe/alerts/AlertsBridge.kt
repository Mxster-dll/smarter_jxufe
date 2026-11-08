package com.example.smarter_jxufe.alerts

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import androidx.core.app.NotificationCompat
import com.example.smarter_jxufe.MainActivity
import com.example.smarter_jxufe.R
import com.example.smarter_jxufe.widget.HomeWidgetBridge
import com.example.smarter_jxufe.widget.HomeWidgetStore
import com.example.smarter_jxufe.widget.WidgetRefreshScheduler
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Flutter ↔ 「通知与预警」的自研数据桥（零第三方依赖）。
 *
 * 通道 `smarter_jxufe/alerts`，方法清单与 Dart 侧
 * `lib/features/alerts/data/alerts_bridge.dart` 逐条对应：
 *
 * Dart → 原生：
 * - `readPrefs` / `writePrefs`：预警偏好（电费模式 / 阈值 / 网费提前天数 / 手动到期日 /
 *   七个开关）的**运行期镜像** —— 真身在 Dart 侧 Hive `alertsPrefs`；
 * - `readState` / `writeState`：预警账本（余量历史 + 已提醒标记 + 成绩课程 / 分数 /
 *   排名 / 体测 / 志愿四份账本）JSON；
 * - `postNotice{id, title, body, route}`：**原生发一条系统通知**（本桥的核心）；
 * - `requestCheckNow`：排一次性的后台检查（设置页「立即检查一次」）。
 *
 * ⚠ **为什么另起一条通道**（而不是搭 `smarter_jxufe/home_widget` 那条）：
 * 预警的偏好镜像与账本要同时被「后台那趟」与「设置页」读写，而 `home_widget` 的后台
 * 入口又要调预警的判定 —— 挂在小组件那条桥上会让 `alerts` 与 `home_widget` 互相
 * import（一条 feature 双向依赖环，`test/core_conventions_test.dart` 的棘轮钉着）。
 * 自己的通道让依赖只剩单向：`home_widget → alerts`。
 *
 * ⚠ **存储仍是同一份**（[HomeWidgetStore] 的 `alert_prefs` / `alert_state`，
 * 与小组件快照同一个 SharedPreferences 文件）：后台那趟与设置页各挂一条桥，
 * 读写的键完全一样，所以谁写谁读都看得见。**为什么不用 Hive**：后台那趟跑在独立的
 * FlutterEngine（另一个 isolate），与主 isolate 同时打开同一个 Hive box 有写冲突风险。
 *
 * ⚠ **通知为什么在原生发而不是走 flutter_local_notifications**：后台那趟只有一个
 * headless isolate，插件要在那边重新初始化一遍；而原生发通知是十几行代码，还能顺手把
 * 「点通知 → 打开 App 并跳到对应页」的 PendingIntent 一起接上（复用小组件那套
 * 「待处理路由」机制，见 [HomeWidgetBridge.EXTRA_ROUTE]）。通道是**懒创建**的。
 */
class AlertsBridge(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    companion object {
        /** 与 Dart 侧 `AlertsBridge.channel` 必须逐字一致（守卫测试钉着）。 */
        const val CHANNEL = "smarter_jxufe/alerts"

        /** 通知通道 id（变了用户对该通道的通知设置会重置）。 */
        const val CHANNEL_ID = "alerts"

        private const val CHANNEL_NAME = "通知与预警"
        private const val CHANNEL_DESC = "电费余量、校园网计费周期、出成绩了、成绩分数变更、排名、体测与志愿时长的提醒"

        private const val TAG = "AlertsBridge"

        /** 小图标：与插件那份同口径（`@mipmap/ic_launcher`）。 */
        private val SMALL_ICON = R.mipmap.ic_launcher
    }

    private val channel = MethodChannel(messenger, CHANNEL).also {
        it.setMethodCallHandler(this)
    }

    /** 主引擎销毁时解绑（后台引擎是一次性的，不需要）。 */
    fun dispose() {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "readPrefs" -> result.success(HomeWidgetStore.readAlertPrefs(context))

            "writePrefs" -> {
                val raw = call.arguments as? String
                if (raw != null) HomeWidgetStore.writeAlertPrefs(context, raw)
                result.success(null)
            }

            "readState" -> result.success(HomeWidgetStore.readAlertState(context))

            "writeState" -> {
                val raw = call.arguments as? String
                if (raw != null) HomeWidgetStore.writeAlertState(context, raw)
                result.success(null)
            }

            "postNotice" -> {
                val args = call.arguments as? Map<*, *>
                val id = (args?.get("id") as? Number)?.toInt()
                val title = args?.get("title") as? String ?: ""
                val body = args?.get("body") as? String ?: ""
                val route = args?.get("route") as? String ?: "dashboard"
                if (id == null) {
                    result.success(false)
                    return
                }
                result.success(postNotice(id, title, body, route))
            }

            // 设置页「立即检查一次」：把一个一次性刷新任务排给系统。
            // ⚠ 排上 ≠ 跑完（取数在另一个 isolate 里，结果写回 alert_state），
            // 所以 Dart 侧那句提示写的是「已安排一次后台检查」。
            "requestCheckNow" -> {
                WidgetRefreshScheduler.refreshNow(context)
                result.success(true)
            }

            else -> result.notImplemented()
        }
    }

    /**
     * 发一条预警通知（**同 id 原地更新**，不叠加）。
     *
     * 任何异常都吞掉并返回 false —— 通知失败绝不能带崩后台那趟刷新。
     * 点通知 → 打开 App 并跳到 [route] 对应的页面（复用小组件那套「待处理路由」，
     * 路由值与 `HomeWidgetLauncher.openRoute` 的 switch 一致）。
     */
    private fun postNotice(id: Int, title: String, body: String, route: String): Boolean {
        return try {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE)
                as? NotificationManager ?: return false
            ensureChannel(manager)

            val intent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                addCategory(Intent.CATEGORY_LAUNCHER)
                putExtra(HomeWidgetBridge.EXTRA_ROUTE, route)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            val pending = PendingIntent.getActivity(
                context,
                id,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val notification = NotificationCompat.Builder(context, CHANNEL_ID)
                .setSmallIcon(SMALL_ICON)
                .setContentTitle(title)
                .setContentText(body)
                // 正文是两行（计费周期 + 剩余天数 / 余量 + 日均），默认样式会折叠成一行。
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setContentIntent(pending)
                .setAutoCancel(true)
                .setCategory(NotificationCompat.CATEGORY_REMINDER)
                .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                .build()
            manager.notify(id, notification)
            Log.i(TAG, "已推送一条预警通知（id=$id）")
            true
        } catch (t: Throwable) {
            Log.w(TAG, "发预警通知失败（已忽略）", t)
            false
        }
    }

    /** 通道懒创建（与 flutter_local_notifications 首次 `show()` 时建通道同口径）。 */
    private fun ensureChannel(manager: NotificationManager) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            CHANNEL_NAME,
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply { description = CHANNEL_DESC }
        manager.createNotificationChannel(channel)
    }
}
