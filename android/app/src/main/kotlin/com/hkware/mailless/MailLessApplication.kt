package com.hkware.mailless

import android.app.Application
import android.content.Context
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import org.json.JSONObject

// Starts Firebase, as Firebase would by itself, except with the project a server asked for if the app was told one
// (lib/firebase_config.dart), and the one it was built with if not. It has to happen here, before anything else runs:
// a notification can start the app with no screen, and Firebase takes its project once per start.
class MailLessApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        val chosen = chosenFirebase(this)
        if (chosen != null) FirebaseApp.initializeApp(this, chosen) else FirebaseApp.initializeApp(this)
    }

    companion object {
        private const val STORE = "mailless_firebase"
        private const val KEY = "project"

        fun firebaseJson(context: Context): String? = context.getSharedPreferences(STORE, MODE_PRIVATE).getString(KEY, null)

        fun useFirebase(context: Context, json: String?) {
            val edit = context.getSharedPreferences(STORE, MODE_PRIVATE).edit()
            if (json == null) edit.remove(KEY) else edit.putString(KEY, json)
            // Written before the app is killed, which is what comes next.
            edit.commit()
        }

        private fun chosenFirebase(context: Context): FirebaseOptions? {
            val json = firebaseJson(context) ?: return null
            return try {
                val it = JSONObject(json)
                FirebaseOptions.Builder()
                    .setApiKey(it.getString("apiKey"))
                    .setApplicationId(it.getString("appId"))
                    .setGcmSenderId(it.getString("messagingSenderId"))
                    .setProjectId(it.getString("projectId"))
                    .build()
            } catch (_: Exception) {
                null
            }
        }
    }
}
