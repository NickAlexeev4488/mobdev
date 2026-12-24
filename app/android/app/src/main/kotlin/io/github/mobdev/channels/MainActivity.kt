package io.github.mobdev.channels

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val manager by lazy { getSystemService(NotificationManager::class.java) }
    private val messages = "messages"
    private lateinit var bridge: MethodChannel
    private var permission: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bridge = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "channels/notifications")
        bridge.setMethodCallHandler { call, result ->
            when (call.method) {
                "enable" -> {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                        if (permission != null) return@setMethodCallHandler result.success(false)
                        permission = result
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 41)
                    } else result.success(manager.areNotificationsEnabled())
                }
                "show" -> {
                    val args = call.arguments as List<*>
                    if (manager.areNotificationsEnabled()) {
                        show(args[0] as String, args[1] as String, args[2] as String, args[3] as Int)
                    }
                    result.success(null)
                }
                "cancel" -> {
                    val args = call.arguments as List<*>
                    val prefix = "${args[0]}/"
                    for (n in manager.activeNotifications) {
                        if (n.tag?.startsWith(prefix) == true && (args[1] == null || n.tag == prefix + args[1])) {
                            manager.cancel(n.tag, n.id)
                        }
                    }
                    result.success(null)
                }
                "takeTap" -> {
                    val user = intent.getStringExtra("user")
                    val id = intent.getStringExtra("channel")
                    intent.removeExtra("user")
                    intent.removeExtra("channel")
                    result.success(if (user != null && id != null) listOf(user, id) else null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == 41) {
            permission?.success(results.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            permission = null
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        bridge.invokeMethod("opened", null)
    }

    private fun show(user: String, id: String, title: String, count: Int) {
        val tag = "$user/$id"
        val open = Intent(this, MainActivity::class.java).apply {
            action = tag
            flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra("user", user)
            putExtra("channel", id)
        }
        val tap = PendingIntent.getActivity(this, 0, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(messages, getString(R.string.messages), NotificationManager.IMPORTANCE_HIGH))
            Notification.Builder(this, messages)
        } else Notification.Builder(this)
        manager.notify(tag, 1, builder.setSmallIcon(android.R.drawable.ic_dialog_email)
            .setContentTitle(title).setContentText(getString(R.string.new_count, count))
            .setContentIntent(tap).setAutoCancel(true).build())
    }
}
