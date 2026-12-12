package com.hkware.mailless

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.webkit.CookieManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // The two kinds of notification the service sends, each of which Android lets you tune on its own.
        // Made here so they exist before the first one arrives; making one again changes nothing.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(NotificationChannel("messages", "New messages", NotificationManager.IMPORTANCE_HIGH))
            manager.createNotificationChannel(NotificationChannel("relay_failures", "Relay failures", NotificationManager.IMPORTANCE_DEFAULT))
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "mailless/cookies").setMethodCallHandler(::cookies)
        MethodChannel(messenger, "mailless/app").setMethodCallHandler { call, result ->
            when (call.method) {
                "version" -> result.success(packageManager.getPackageInfo(packageName, 0).versionName)
                "firebase" -> result.success(MailLessApplication.firebaseJson(this))
                "useFirebase" -> {
                    MailLessApplication.useFirebase(this, call.arguments as String?)
                    result.success(null)
                }
                "restart" -> {
                    // A new start of the app in its own task, then the end of this process, which is what makes Firebase
                    // start over. The result is never sent: there is nobody left to read it.
                    val launch = packageManager.getLaunchIntentForPackage(packageName)!!
                    startActivity(Intent.makeRestartActivityTask(launch.component))
                    Runtime.getRuntime().exit(0)
                }
                "notificationSettings" -> {
                    startActivity(
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                        } else {
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null))
                        },
                    )
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    // Hands the session from the native sign-in screens to the web view, and reads it back for the few calls the
    // app makes itself (lib/device.dart).
    private fun cookies(call: MethodCall, result: MethodChannel.Result) {
        val url = call.argument<String>("url") ?: return result.notImplemented()
        val store = CookieManager.getInstance()
        if (call.method == "get") return result.success(store.getCookie(url))
        val cookies = call.argument<List<String>>("cookies")
        if (call.method != "set" || cookies == null) return result.notImplemented()
        var waiting = cookies.size
        var refused = false
        fun done() {
            store.flush()
            if (refused) result.error("refused", "The session couldn't be saved.", null) else result.success(null)
        }
        if (waiting == 0) return done()
        for (cookie in cookies) {
            store.setCookie(url, cookie) { kept ->
                if (!kept) refused = true
                if (--waiting == 0) done()
            }
        }
    }
}
