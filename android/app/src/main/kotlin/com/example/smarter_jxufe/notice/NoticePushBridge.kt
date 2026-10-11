package com.example.smarter_jxufe.notice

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
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/**
 * Flutter ↔ 学习通通知轮询的自研数据桥（零第三方依赖）。
 *
 * 通道 `smarter_jxufe/notice_poll`，方法清单与 Dart 侧
 * `lib/features/chaoxing/data/chaoxing_notice_push_bridge.dart` 逐条对应：
 *
 * Dart → 原生：
 * - `configure{enabled, intervalMinutes}`：写偏好镜像 + 排程/取消周期任务，返回是否已排上；
 * - `checkNow`：立刻排一次一次性任务；
 * - `readConfig` / `readState` / `writeState`：后台 isolate 与设置页共用；
 * - `readAuth`：读**桌面小组件那份** `smarter_home_widget.auth` 里的 `username` / `tgc`
 *   （同一份凭据只存一处，见 `NoticePollStore` 的注释）；
 * - `postNotice{id, title, body}`：**原生发一条系统通知**（本桥的核心）；
 * - `backgroundDone`：结束 JobService。
 *
 * 两处引擎都会挂本桥：主引擎（设置页读状态 / 改开关）与后台 headless 引擎
 * （`NoticePollJobService` 里挂的那份带 `onBackgroundDone`）。
 *
 * ⚠ **通知为什么在原生发而不是走 flutter_local_notifications**：后台那趟只有一个
 * headless isolate，插件要在那边重新初始化一遍；而原生发通知是十几行代码，还能顺手把
 * 「点通知 → 打开 App 并跳到学习通页」的 PendingIntent 一起接上（复用小组件那套
 * 「待处理路由」机制，见 [HomeWidgetBridge.EXTRA_ROUTE]）。通道是**懒创建**的：
 * 插件那边的四个通道同样是首次 `show()` 时才建，这里照同一口径在首次发通知时建。
 */
class NoticePushBridge(
    private val context: Context,
    messenger: BinaryMessenger,
    /** 后台引擎回调：收到 Dart 的 `backgroundDone` 后结束 JobService。 */
    private val onBackgroundDone: (() -> Unit)? = null,
) : MethodChannel.MethodCallHandler {

    companion object {
        /** 与 Dart 侧 `ChaoxingNoticePushBridge.channel` 必须逐字一致（守卫测试钉着）。 */
        const val CHANNEL = "smarter_jxufe/notice_poll"

        /** 通知通道 id（变了用户对该通道的通知设置会重置）。 */
        const val CHANNEL_ID = "chaoxing_notice"

        private const val CHANNEL_NAME = "学习通消息"
        private const val CHANNEL_DESC = "学习通通知收件箱里的新消息（后台定时检查后推送）"

        /** 点通知要跳的路由；取值与 `HomeWidgetLauncher.openRoute` 的 switch 一致。 */
        private const val ROUTE_CHAOXING = "chaoxing"

        private const val TAG = "NoticePushBridge"

        /** 小图标：与 Flutter 插件那份同口径（`@mipmap/ic_launcher`）。 */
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
            "configure" -> {
                val args = call.arguments as? Map<*, *>
                val enabled = args?.get("enabled") == true
                val minutes = (args?.get("intervalMinutes") as? Number)?.toInt() ?: 15
                NoticePollStore.writeConfig(context, enabled, minutes)
                val scheduled = if (enabled) {
                    NoticePollScheduler.ensurePeriodic(context, minutes)
                } else {
                    // 关掉开关 → 撤下两个任务（偏好本身留在 Dart 侧 Hive，开回来还在）。
                    NoticePollScheduler.cancel(context)
                    false
                }
                Log.i(TAG, "configure: enabled=$enabled every=${minutes}min scheduled=$scheduled")
                result.success(scheduled)
            }

            "checkNow" -> {
                // 开关关着就不排（用户可能是先关后点，按钮本该置灰，这里再兜一道）。
                val enabled = NoticePollStore.readEnabled(context)
                result.success(enabled && NoticePollScheduler.checkNow(context))
            }

            "readConfig" -> result.success(
                mapOf(
                    "enabled" to NoticePollStore.readEnabled(context),
                    "intervalMinutes" to NoticePollStore.readInterval(context),
                )
            )

            "readState" -> result.success(NoticePollStore.readState(context))

            "writeState" -> {
                val raw = call.arguments as? String
                if (raw != null) NoticePollStore.writeState(context, raw)
                result.success(null)
            }

            "readAuth" -> {
                // ⚠ 凭据：只回字段值本身，**任何值都不进日志**（同 §30 的凭据纪律）。
                val auth = runCatching {
                    JSONObject(HomeWidgetStore.readAuth(context))
                }.getOrNull()
                result.success(
                    mapOf(
                        "username" to (auth?.optString("username") ?: ""),
                        "tgc" to (auth?.optString("tgc") ?: ""),
                    )
                )
            }

            "postNotice" -> {
                val args = call.arguments as? Map<*, *>
                val id = (args?.get("id") as? Number)?.toInt()
                val title = args?.get("title") as? String ?: ""
                val body = args?.get("body") as? String ?: ""
                if (id == null) {
                    result.success(false)
                    return
                }
                result.success(postNotice(id, title, body))
            }

            // 后台 isolate 跑完（仅后台引擎会用到）
            "backgroundDone" -> {
                result.success(null)
                onBackgroundDone?.invoke()
            }

            else -> result.notImplemented()
        }
    }

    /** 发一条通知（同 id 原地更新）。任何异常都吞掉并返回 false —— 通知失败绝不能带崩 App。 */
    private fun postNotice(id: Int, title: String, body: String): Boolean {
        return try {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE)
                as? NotificationManager ?: return false
            ensureChannel(manager)

            // 点通知 → 打开 App 并跳到学习通页：**复用小组件那套「待处理路由」**
            // （MainActivity.handleWidgetIntent 读这个 extra，冷启动落盘 / 热启动推给 Dart）。
            val intent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                addCategory(Intent.CATEGORY_LAUNCHER)
                putExtra(HomeWidgetBridge.EXTRA_ROUTE, ROUTE_CHAOXING)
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
                // 正文是「发件人 · 时间」+ 摘要两行：默认样式会折叠成一行，用 BigText 展开
                // （插件那四类通知没上样式，这里是有意为之 —— 通知的价值就在正文）。
                .setStyle(NotificationCompat.BigTextStyle().bigText(body))
                .setContentIntent(pending)
                .setAutoCancel(true)
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .build()
            manager.notify(id, notification)
            Log.i(TAG, "已推送一条学习通通知（id=$id）")
            true
        } catch (t: Throwable) {
            Log.w(TAG, "发通知失败（已忽略）", t)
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
            NotificationManager.IMPORTANCE_HIGH,
        ).apply { description = CHANNEL_DESC }
        manager.createNotificationChannel(channel)
    }
}
