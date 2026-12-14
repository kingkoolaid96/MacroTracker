package org.macrotracker.macro_tracker

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Only the application context is retained by the channel callback.
        val app = applicationContext
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.macrotracker/update")
            .setMethodCallHandler { call, result -> UpdateBridge.handle(app, call, result) }
    }

    override fun onResume() {
        super.onResume()
        UpdateBridge.resumed(this)
    }

    override fun onPause() {
        UpdateBridge.paused(this)
        super.onPause()
    }

    override fun onDestroy() {
        UpdateBridge.paused(this)
        super.onDestroy()
    }

}
