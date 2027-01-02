package io.github.danielwu05.borrd

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

// The biometric prompt needs a FragmentActivity.
class MainActivity : FlutterFragmentActivity() {
    // Back on the start page puts the app in the background, as Android 12 and
    // later do by themselves. Ending it would lose drafts kept in memory.
    override fun finishAfterTransition() {
        if (!isTaskRoot || !moveTaskToBack(true)) super.finishAfterTransition()
    }

    // For AndroidUpdater in lib/platform/updater.dart.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "io.github.danielwu05.borrd/update",
        ).setMethodCallHandler { call, result ->
            if (call.method != "install") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                result.success(install(File(call.arguments as String)))
            } catch (e: ActivityNotFoundException) {
                result.error("install", e.message, null)
            } catch (e: IllegalArgumentException) {
                result.error("install", e.message, null)
            }
        }
    }

    // False when the user has to allow it first, in the settings this opens.
    private fun install(file: File): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            startActivity(
                Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName"),
                )
            )
            return false
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.update", file)
        startActivity(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        )
        return true
    }
}
