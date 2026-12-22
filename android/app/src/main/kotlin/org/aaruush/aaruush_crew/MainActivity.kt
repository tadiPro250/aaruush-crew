package org.aaruush.aaruush_crew

import android.Manifest.permission.POST_NOTIFICATIONS
import android.content.Intent
import android.content.pm.PackageManager.PERMISSION_GRANTED
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

/** The app's window, and the phone's half of lib/phone.dart. */
class MainActivity : FlutterActivity() {
    companion object {
        /** On screen right now, so the app shows news itself. */
        @Volatile var visible = false
    }

    private var phone: MethodChannel? = null
    private var asking: MethodChannel.Result? = null
    private var launchedBy: Map<String, String>? = null

    override fun onCreate(state: Bundle?) {
        if (state == null) launchedBy = Crew.target(intent)
        super.onCreate(state)
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        phone = MethodChannel(engine.dartExecutor.binaryMessenger, "crew/phone").apply { setMethodCallHandler(::handle) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        Crew.target(intent)?.let { phone?.invokeMethod("tapped", it) }
    }

    override fun onStart() { super.onStart(); visible = true }
    override fun onStop() { visible = false; super.onStop() }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "version" -> result.success(packageManager.getPackageInfo(packageName, 0).versionName)
            "share" -> {
                val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                startActivity(Intent.createChooser(send, null))
                result.success(null)
            }
            "permission" -> result.success(permission())
            "askPermission" -> if (Build.VERSION.SDK_INT >= 33 && permission() == "ask" && asking == null) {
                asking = result
                requestPermissions(arrayOf(POST_NOTIFICATIONS), 1)
            } else result.success(permission())
            "openSettings" -> {
                startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
                result.success(null)
            }
            "sync" -> { Crew.sync(this, call.arguments as String); result.success(null) }
            "pull" -> { applicationContext.let { thread { Crew.check(it) } }; result.success(null) }
            "clear" -> { Crew.clear(this); result.success(null) }
            "launchedBy" -> { result.success(launchedBy); launchedBy = null }
            else -> result.notImplemented()
        }
    }

    private val asked get() = getSharedPreferences("phone", MODE_PRIVATE)

    /** Android shows its question at most twice; after that only the settings page can turn notifications on. */
    private fun permission(): String = when {
        NotificationManagerCompat.from(this).areNotificationsEnabled() -> "granted"
        Build.VERSION.SDK_INT < 33 -> "denied"
        !asked.getBoolean("asked", false) || shouldShowRequestPermissionRationale(POST_NOTIFICATIONS) -> "ask"
        else -> "denied"
    }

    override fun onRequestPermissionsResult(code: Int, names: Array<String>, grants: IntArray) {
        super.onRequestPermissionsResult(code, names, grants)
        if (code != 1) return
        // No answer at all means the question was swept away, so it can be asked again.
        if (grants.isNotEmpty()) asked.edit().putBoolean("asked", true).apply()
        asking?.success(if (grants.firstOrNull() == PERMISSION_GRANTED) "granted" else permission())
        asking = null
    }
}
