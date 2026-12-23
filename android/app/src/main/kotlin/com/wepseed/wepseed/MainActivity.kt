
package com.wepseed.wepseed

import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val profiles = PluginProfiles(applicationContext)
        profiles.reclaim()
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "wepseed/plugin-view", PluginBrowserFactory(messenger, profiles)
        )
        MethodChannel(messenger, "wepseed/plugin-browser").setMethodCallHandler { call, result ->
            when (call.method) {
                "unmetered" -> {
                    val cm = getSystemService(android.net.ConnectivityManager::class.java)
                    result.success(cm.activeNetwork != null && !cm.isActiveNetworkMetered)
                }
                "available" -> result.success(browserAvailable())
                "clear" -> try {
                    profiles.clear(call.arguments as String)
                    result.success(null)
                } catch (e: Exception){result.error("clear","请稍后重试",null)}
                else -> result.notImplemented()
            }
        }
    }
}
