package com.example.smarter_jxufe.notice

import android.app.job.JobParameters
import android.app.job.JobService
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineGroup
import io.flutter.embedding.engine.dart.DartExecutor

/**
 * 学习通通知轮询执行体：拉起一个 headless FlutterEngine，跑 Dart 入口
 * `chaoxingNoticePollMain`（命名入口点），跑完由 Dart 回调 `backgroundDone`
 * 通知本服务结束。
 *
 * 与 `WidgetRefreshJobService` 是同一条链路的两个实例（照抄其结构，包括
 * `FlutterEngineGroup` 与兜底超时）—— 差别只有入口点、桥与 TAG。
 */
class NoticePollJobService : JobService() {

    companion object {
        private const val TAG = "NoticePollJob"

        /** Dart 侧入口函数名（root library `lib/main.dart` 转发到
         *  `lib/features/chaoxing/data/chaoxing_notice_poll_entry.dart`）。
         *  ⚠ 必须定义在 root library：Flutter 只在 `lib/main.dart` 里解析命名入口点
         *  （§10.2 踩过：定义在子库 → 引擎建不起来且**静默失效**）。 */
        private const val ENTRY_POINT = "chaoxingNoticePollMain"

        /** 兜底超时：Dart 侧异常没上报也一定会结束，避免占着引擎不放。
         *  比小组件那边宽 30 秒 —— 这里每趟都要重走一遍换证链（≈6~7 个请求）。 */
        private const val TIMEOUT_MS = 90_000L
    }

    private var engine: FlutterEngine? = null
    private var engineGroup: FlutterEngineGroup? = null
    private var params: JobParameters? = null
    private var finished = false
    private val handler = Handler(Looper.getMainLooper())
    private val timeoutRunnable = Runnable { finishJob() }

    override fun onStartJob(params: JobParameters): Boolean {
        this.params = params
        Log.i(TAG, "onStartJob 收到请求（准备拉起 headless 引擎）")
        return try {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(applicationContext)
            loader.ensureInitializationComplete(applicationContext, null)

            // ⚠️ 不能用 FlutterEngine(context)：单参构造会立刻执行默认入口点 `main`，
            // headless 场景下解析失败。createAndRunEngine 只跑我们指定的入口点。
            val entrypoint = DartExecutor.DartEntrypoint(
                loader.findAppBundlePath(),
                ENTRY_POINT,
            )
            val group = FlutterEngineGroup(applicationContext)
            val flutterEngine = group.createAndRunEngine(applicationContext, entrypoint)
            engineGroup = group
            engine = flutterEngine
            Log.i(TAG, "headless 引擎已创建，入口点=$ENTRY_POINT，等待 Dart 侧回报")

            // 后台引擎同样挂桥：读偏好镜像 / 账本 / 认证快照，发通知，上报完成。
            NoticePushBridge(applicationContext, flutterEngine.dartExecutor.binaryMessenger) {
                Log.i(TAG, "Dart 侧回报 backgroundDone")
                finishJob()
            }
            handler.postDelayed(timeoutRunnable, TIMEOUT_MS)
            true
        } catch (e: Throwable) {
            // 兜住 Throwable：引擎/桥初始化失败可能是 Error（如缺类）。
            Log.e(TAG, "启动通知轮询引擎失败", e)
            finishJob()
            false
        }
    }

    override fun onStopJob(params: JobParameters): Boolean {
        // 被系统中断（如约束不再满足）→ 销毁引擎并允许重试。
        Log.i(TAG, "onStopJob 被系统中断，销毁引擎并重试")
        finishJob()
        return true
    }

    private fun finishJob() {
        if (finished) return
        finished = true
        Log.i(TAG, "通知轮询结束（销毁引擎）")
        handler.removeCallbacks(timeoutRunnable)
        try {
            engine?.destroy()
        } catch (e: Exception) {
            Log.w(TAG, "销毁后台引擎失败", e)
        }
        engine = null
        engineGroup = null
        params?.let { jobFinished(it, false) }
        params = null
    }
}
