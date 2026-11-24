package com.example.auto_finance

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.work.BackoffPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.TimeZone
import java.util.concurrent.TimeUnit

class InsightAlertWorker(context: Context, parameters: WorkerParameters) : Worker(context, parameters) {
    override fun doWork(): Result = synchronized(lock) {
        val context = applicationContext
        val prefs = preferences(context)
        if (!enabled(context)) return@synchronized Result.success()
        val now = System.currentTimeMillis()
        val delivery = nextDelivery(prefs, now) ?: return@synchronized Result.success()
        if (delivery.at > now) return@synchronized Result.retry()

        val manager = context.getSystemService(NotificationManager::class.java)
        if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) {
            return@synchronized Result.success()
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(NotificationChannel(
                CHANNEL, "Insight keuangan", NotificationManager.IMPORTANCE_DEFAULT
            ))
            if (manager.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE) {
                return@synchronized Result.success()
            }
        }
        val open = PendingIntent.getActivity(
            context, NOTIFICATION_ID,
            Intent(context, MainActivity::class.java).apply {
                action = OPEN_INSIGHTS
                flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notification = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("Ada insight baru di Auto Finance")
            .setContentText("Buka Inbox untuk melihat rinciannya.")
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setContentIntent(open)
            .setAutoCancel(true)
            .build()
        try {
            manager.notify(NOTIFICATION_ID, notification)
        } catch (_: SecurityException) {
            return@synchronized Result.success()
        }
        val sent = prefs.getStringSet("sent_ids", emptySet()).orEmpty()
        prefs.edit().putLong("last_sent", now)
            .putStringSet("sent_ids", sent + delivery.id).apply()
        nextDelivery(prefs, now)?.let {
            enqueue(context, it, now, ExistingWorkPolicy.APPEND_OR_REPLACE)
        }
        Result.success()
    }

    companion object {
        const val OPEN_INSIGHTS = "com.example.auto_finance.OPEN_INSIGHTS"
        private const val CHANNEL = "financial_insight_alerts"
        private const val WORK = "financial_insight_alert"
        private const val NOTIFICATION_ID = 9024
        private val lock = Any()
        private val dailyInterval = TimeUnit.DAYS.toMillis(1)

        private fun preferences(context: Context) =
            context.getSharedPreferences("financial_insight_delivery", Context.MODE_PRIVATE)

        fun enabled(context: Context) = preferences(context).getBoolean("enabled", false)

        fun setEnabled(context: Context, enabled: Boolean) = synchronized(lock) {
            val editor = preferences(context).edit().putBoolean("enabled", enabled)
            if (!enabled) editor.remove(QUEUE)
            editor.apply()
            if (!enabled) {
                WorkManager.getInstance(context).cancelUniqueWork(WORK)
                context.getSystemService(NotificationManager::class.java).cancel(NOTIFICATION_ID)
            }
        }

        private const val QUEUE = "candidates_v2"

        private data class Delivery(val id: String, val at: Long)

        fun update(context: Context, candidates: List<Map<*, *>>) = synchronized(lock) {
            if (!enabled(context)) return@synchronized
            val prefs = preferences(context)
            val payload = JSONArray().apply {
                for (row in candidates) {
                    val id = row["id"] as? String ?: continue
                    val expiry = (row["expiry"] as? Number)?.toLong() ?: continue
                    val ready = (row["ready"] as? Number)?.toLong() ?: 0L
                    put(JSONObject().put("id", id).put("expiry", expiry).put("ready", ready))
                }
            }.toString()
            val changed = prefs.getString(QUEUE, null) != payload
            if (changed) prefs.edit().putString(QUEUE, payload).apply()

            val now = System.currentTimeMillis()
            val delivery = nextDelivery(prefs, now)
            if (delivery == null) {
                WorkManager.getInstance(context).cancelUniqueWork(WORK)
            } else {
                enqueue(context, delivery, now, if (changed) ExistingWorkPolicy.REPLACE else ExistingWorkPolicy.KEEP)
            }
        }

        private fun nextDelivery(prefs: android.content.SharedPreferences, now: Long): Delivery? {
            val rows = JSONArray(prefs.getString(QUEUE, "[]"))
            val sent = prefs.getStringSet("sent_ids", emptySet()).orEmpty()
            val lastSent = prefs.getLong("last_sent", 0)
            var next: Delivery? = null
            for (index in 0 until rows.length()) {
                val row = rows.getJSONObject(index)
                val id = row.getString("id")
                if (id in sent) continue
                val at = nextAllowedAt(maxOf(now, row.getLong("ready")), lastSent)
                if (at >= row.getLong("expiry")) continue
                if (next == null || at < next.at) next = Delivery(id, at)
            }
            return next
        }

        private fun enqueue(context: Context, delivery: Delivery, now: Long, policy: ExistingWorkPolicy) {
            val request = OneTimeWorkRequestBuilder<InsightAlertWorker>()
                .setInitialDelay((delivery.at - now).coerceAtLeast(0), TimeUnit.MILLISECONDS)
                .setBackoffCriteria(BackoffPolicy.LINEAR, 15, TimeUnit.MINUTES)
                .build()
            WorkManager.getInstance(context).enqueueUniqueWork(WORK, policy, request)
        }

        internal fun nextAllowedAt(
            now: Long,
            lastSent: Long,
            timeZone: TimeZone = TimeZone.getDefault()
        ): Long {
            val time = maxOf(now, lastSent + dailyInterval)
            val calendar = Calendar.getInstance(timeZone).apply { timeInMillis = time }
            val hour = calendar.get(Calendar.HOUR_OF_DAY)
            if (hour in 7..21) return time
            if (hour >= 22) calendar.add(Calendar.DAY_OF_YEAR, 1)
            calendar.set(Calendar.HOUR_OF_DAY, 7)
            calendar.set(Calendar.MINUTE, 0)
            calendar.set(Calendar.SECOND, 0)
            calendar.set(Calendar.MILLISECOND, 0)
            return calendar.timeInMillis
        }
    }
}
