package com.example.blink_health

import android.content.Context
import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val antChannelName = "com.blinkhealth/ant_plus"
    private val antEventChannelName = "com.blinkhealth/ant_plus_stream"
    private val widgetChannelName = "com.blinkhealth/widget"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, antChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "isAvailable" -> result.success(isAntServiceInstalled())
                "startListening" -> {
                    if (!isAntServiceInstalled()) {
                        result.error("ANT_UNAVAILABLE", "ANT+ service not installed", null)
                    } else {
                        result.error("ANT_NOT_IMPLEMENTED", "ANT+ SDK integration not implemented yet", null)
                    }
                }
                "stopListening" -> result.success(null)
                else -> result.notImplemented()
            }
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, antEventChannelName).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    // Placeholder for ANT+ HR stream integration.
                }

                override fun onCancel(arguments: Any?) {
                }
            }
        )

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, widgetChannelName).setMethodCallHandler { call, result ->
            when (call.method) {
                "updateBpm" -> {
                    val bpm = call.argument<Int>("bpm") ?: 0
                    val prefs = getSharedPreferences("blink_health_widget", Context.MODE_PRIVATE)
                    prefs.edit().putInt("bpm", bpm).apply()
                    HrWidgetProvider.updateAllWidgets(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun isAntServiceInstalled(): Boolean {
        val antRadio = "com.dsi.ant.service.socket"
        val antPlugins = "com.dsi.ant.plugins.antplus"
        return isPackageInstalled(antRadio) && isPackageInstalled(antPlugins)
    }

    private fun isPackageInstalled(packageName: String): Boolean {
        return try {
            packageManager.getPackageInfo(packageName, 0)
            true
        } catch (ex: PackageManager.NameNotFoundException) {
            false
        }
    }
}
