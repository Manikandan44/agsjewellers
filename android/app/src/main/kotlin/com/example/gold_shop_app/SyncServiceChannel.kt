package com.example.gold_shop_app

import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Dart side: lib/core/network/sync_keepalive.dart
class SyncServiceChannel(private val context: Context, engine: FlutterEngine) {
    init {
        MethodChannel(engine.dartExecutor.binaryMessenger, "ags/sync_service")
            .setMethodCallHandler { call, result ->
                try {
                    val intent = Intent(context, SyncForegroundService::class.java)
                    when (call.method) {
                        "start" -> ContextCompat.startForegroundService(context, intent)
                        "stop" -> context.stopService(intent)
                        else -> { result.notImplemented(); return@setMethodCallHandler }
                    }
                    result.success(true)
                } catch (e: Exception) {
                    result.error("sync_service", e.message, null)
                }
            }
    }
}
