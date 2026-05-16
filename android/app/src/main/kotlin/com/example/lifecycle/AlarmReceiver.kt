package com.example.lifecycle

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context?, intent: Intent?) {
        if (context == null || intent == null) return

        val alarmId = intent.getStringExtra("alarmId") ?: return

        // 1. Show notification
        showNotification(context, alarmId)

        // 2. Log triggered status to JSON file
        updateScheduledAlarmsJson(context, alarmId)

        // 3. Log event to lifecycle_events.log
        appendLifecycleEventLog(context, alarmId)
    }

    private fun showNotification(context: Context, alarmId: String) {
        val notificationManager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val channelId = "alarm_service_channel"

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId,
                "Alarm Notifications",
                NotificationManager.IMPORTANCE_HIGH
            )
            notificationManager.createNotificationChannel(channel)
        }

        val launchIntent = Intent(context, MainActivity::class.java)
        val pendingIntent = PendingIntent.getActivity(
            context,
            alarmId.hashCode(),
            launchIntent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )

        val notification = NotificationCompat.Builder(context, channelId)
            .setContentTitle("Alarm Triggered!")
            .setContentText("Alarm $alarmId has fired.")
            .setSmallIcon(android.R.drawable.ic_lock_idle_alarm)
            .setContentIntent(pendingIntent)
            .setAutoCancel(true)
            .build()

        notificationManager.notify(alarmId.hashCode(), notification)
    }

    private fun updateScheduledAlarmsJson(context: Context, alarmId: String) {
        try {
            val appFlutterDir = File(context.filesDir.parentFile, "app_flutter")
            val appDataDir = File(appFlutterDir, "app_data")
            if (!appDataDir.exists()) {
                appDataDir.mkdirs()
            }
            val alarmFile = File(appDataDir, "scheduled_alarms.json")
            
            val alarmsList = ArrayList<JSONObject>()
            if (alarmFile.exists()) {
                val content = alarmFile.readText()
                val root = JSONObject(content)
                val arr = root.optJSONArray("alarms")
                if (arr != null) {
                    for (i in 0 until arr.length()) {
                        alarmsList.add(arr.getJSONObject(i))
                    }
                }
            }

            var found = false
            for (obj in alarmsList) {
                if (obj.optString("id") == alarmId) {
                    obj.put("triggered", true)
                    found = true
                }
            }

            if (!found) {
                val newAlarm = JSONObject().apply {
                    put("id", alarmId)
                    put("scheduledTime", getIsoTimestamp(System.currentTimeMillis()))
                    put("triggered", true)
                    put("createdAt", getIsoTimestamp(System.currentTimeMillis()))
                }
                alarmsList.add(newAlarm)
            }

            val rootObj = JSONObject().apply {
                val newArr = JSONArray()
                for (obj in alarmsList) {
                    newArr.put(obj)
                }
                put("alarms", newArr)
            }

            alarmFile.writeText(rootObj.toString(2))
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun appendLifecycleEventLog(context: Context, alarmId: String) {
        try {
            val appFlutterDir = File(context.filesDir.parentFile, "app_flutter")
            val appDataDir = File(appFlutterDir, "app_data")
            if (!appDataDir.exists()) {
                appDataDir.mkdirs()
            }
            val logFile = File(appDataDir, "lifecycle_events.log")
            
            val timestamp = getIsoTimestamp(System.currentTimeMillis())
            val eventType = "alarm_triggered"
            val metadata = JSONObject().apply {
                put("id", alarmId)
            }
            
            val line = "[$timestamp] [$eventType] ${metadata.toString()}\n"
            logFile.appendText(line)
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun getIsoTimestamp(ms: Long): String {
        val sdf = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US)
        sdf.timeZone = TimeZone.getTimeZone("UTC")
        return sdf.format(Date(ms))
    }
}
