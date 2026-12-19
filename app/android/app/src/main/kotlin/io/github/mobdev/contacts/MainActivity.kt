package io.github.mobdev.contacts

import android.provider.ContactsContract.Contacts
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val queue = messenger.makeBackgroundTaskQueue()
        MethodChannel(messenger, "contacts/versions", StandardMethodCodec.INSTANCE, queue)
            .setMethodCallHandler { call, result ->
            if (call.method != "read") return@setMethodCallHandler result.notImplemented()
            val columns = arrayOf(Contacts._ID, Contacts.CONTACT_LAST_UPDATED_TIMESTAMP)
            val versions = linkedMapOf<String, Long>()
            val cursor = contentResolver.query(Contacts.CONTENT_URI, columns, null, null, Contacts.SORT_KEY_PRIMARY)
                ?: return@setMethodCallHandler result.error("query", null, null)
            cursor.use {
                while (it.moveToNext()) versions[it.getString(0)] = it.getLong(1)
            }
            result.success(versions)
        }
    }
}
