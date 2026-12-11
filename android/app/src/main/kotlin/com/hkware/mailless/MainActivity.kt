package com.hkware.mailless

import android.webkit.CookieManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // Hands the session from the native sign-in screens to the web view (lib/device.dart).
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mailless/cookies").setMethodCallHandler { call, result ->
            val url = call.argument<String>("url")
            val cookies = call.argument<List<String>>("cookies")
            if (call.method != "set" || url == null || cookies == null) return@setMethodCallHandler result.notImplemented()
            val store = CookieManager.getInstance()
            var waiting = cookies.size
            var refused = false
            fun done() {
                store.flush()
                if (refused) result.error("refused", "The session couldn't be saved.", null) else result.success(null)
            }
            if (waiting == 0) return@setMethodCallHandler done()
            for (cookie in cookies) {
                store.setCookie(url, cookie) { kept ->
                    if (!kept) refused = true
                    if (--waiting == 0) done()
                }
            }
        }
    }
}
