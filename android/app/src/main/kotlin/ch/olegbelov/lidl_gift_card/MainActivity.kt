package ch.olegbelov.lidl_gift_card

import android.content.Intent
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    /** Lets Dart start other installed apps (see lib/services/external_apps.dart). */
    private val appsChannel = "ch.olegbelov.lidl_gift_card/apps"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, appsChannel)
            .setMethodCallHandler { call, result ->
                val packageName = call.argument<String>("package")
                when (call.method) {
                    "launchApp" -> result.success(packageName != null && launchApp(packageName))
                    "openStore" -> result.success(packageName != null && openStore(packageName))
                    else -> result.notImplemented()
                }
            }
    }

    /** Starts the app's launcher activity; false when it is not installed. */
    private fun launchApp(packageName: String): Boolean {
        val intent = packageManager.getLaunchIntentForPackage(packageName) ?: return false
        return try {
            startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }
    }

    /** Opens the Play Store listing; false when no store can handle it. */
    private fun openStore(packageName: String): Boolean {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$packageName"))
        return try {
            startActivity(intent)
            true
        } catch (e: Exception) {
            false
        }
    }
}
