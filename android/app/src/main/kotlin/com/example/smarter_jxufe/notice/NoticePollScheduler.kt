package com.example.smarter_jxufe.notice

import android.app.job.JobInfo
import android.app.job.JobScheduler
import android.content.ComponentName
import android.content.Context
import android.os.Build

/**
 * 学习通通知轮询的排程（framework `JobScheduler`，零第三方依赖 —— 与桌面小组件同一套，
 * 见 AGENTS.md §10 与 §46）。
 *
 * - **周期任务**：每 15 分钟检查一次通知收件箱（`JobScheduler` 的周期下限就是 15 分钟，
 *   再小系统也会抬到 15）；`setPersisted(true)` 让它在重启后由系统自动恢复
 *   （需 `RECEIVE_BOOT_COMPLETED`，清单里已有）。
 * - **一次性任务**：用户点「立即检查一次」或刚打开开关时立刻跑一趟
 *   （打开开关那一趟只播种、不推送，好让下一趟真的能推）。
 *
 * 与 `WidgetRefreshScheduler` 的差别只有三处：job id 换到 8810 / 8811（那几个是
 * 8802 / 8803）、周期 15 分钟（那边 16 分钟）、多了 [cancel]（开关关掉要撤下来）。
 * ⚠ 实际触发时刻由系统在省电策略下决定，**可能推迟**（国产 ROM 上尤其明显）——
 * 界面文案不许承诺「准点」。
 */
object NoticePollScheduler {
    private const val PERIODIC_JOB_ID = 8810
    private const val ONE_SHOT_JOB_ID = 8811

    /** JobScheduler 允许的最小周期（分钟）：比它小的值一律抬到这里（否则 setPeriodic 抛异常）。 */
    private const val MIN_PERIOD_MINUTES = 15

    private fun scheduler(context: Context): JobScheduler? =
        context.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler

    private fun pendingJob(scheduler: JobScheduler, jobId: Int): JobInfo? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            scheduler.getPendingJob(jobId)
        } else {
            scheduler.allPendingJobs.firstOrNull { it.id == jobId }
        }

    /**
     * 保证周期任务已按 [intervalMinutes] 排程（幂等）。返回是否已排上。
     *
     * 周期一致时**什么都不做**（不重置周期 —— 每次回前台都会调到这里）；
     * 用户在设置页改了频率才取消重排。
     */
    fun ensurePeriodic(context: Context, intervalMinutes: Int): Boolean {
        val minutes = if (intervalMinutes < MIN_PERIOD_MINUTES) {
            MIN_PERIOD_MINUTES
        } else {
            intervalMinutes
        }
        val periodMs = minutes * 60 * 1000L
        val scheduler = scheduler(context) ?: return false

        val existing = pendingJob(scheduler, PERIODIC_JOB_ID)
        if (existing != null && existing.intervalMillis == periodMs) return true
        if (existing != null) {
            runCatching { scheduler.cancel(PERIODIC_JOB_ID) }
        }

        val job = JobInfo.Builder(
            PERIODIC_JOB_ID,
            ComponentName(context, NoticePollJobService::class.java),
        )
            .setPeriodic(periodMs)
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .setPersisted(true)
            .build()
        return runCatching { scheduler.schedule(job) == JobScheduler.RESULT_SUCCESS }
            .getOrDefault(false)
    }

    /** 立即检查一次（已在排队则忽略，避免连点排一串）。返回是否已排上。 */
    fun checkNow(context: Context): Boolean {
        val scheduler = scheduler(context) ?: return false
        if (pendingJob(scheduler, ONE_SHOT_JOB_ID) != null) return true
        val job = JobInfo.Builder(
            ONE_SHOT_JOB_ID,
            ComponentName(context, NoticePollJobService::class.java),
        )
            .setMinimumLatency(0)
            .setOverrideDeadline(20_000)
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .build()
        return runCatching { scheduler.schedule(job) == JobScheduler.RESULT_SUCCESS }
            .getOrDefault(false)
    }

    /** 撤下本模块的两个任务（关掉开关 / 退出登录）。 */
    fun cancel(context: Context) {
        val scheduler = scheduler(context) ?: return
        runCatching {
            scheduler.cancel(PERIODIC_JOB_ID)
            scheduler.cancel(ONE_SHOT_JOB_ID)
        }
    }
}
