package com.magezi.berea

import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.Context
import android.net.ConnectivityManager
import android.net.Uri
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "berea/app")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // The installed app's own file, so it can be handed to the share sheet and passed on.
                    "apkPath" -> result.success(applicationInfo.sourceDir)
                    // Whether Android already lets Berea install apps. Asked before a download starts, so a
                    // reader on a slow connection is never made to fetch 60 MB only to be stopped at the end.
                    "canInstallApks" -> result.success(packageManager.canRequestPackageInstalls())
                    // Whether Android treats the connection in use as metered. A phone on another phone's
                    // hotspot reports Wi-Fi to the connectivity plugin, but Android flags that network as
                    // metered, so this is how a download there is told apart from one on free Wi-Fi.
                    "isMetered" -> result.success(isMetered())
                    // Opens the screen where the reader allows Berea to install apps.
                    "requestInstallPermission" -> result.success(openInstallPermission())
                    // Hands a downloaded update to Android's installer, which asks the reader to confirm
                    // and refuses a file not signed with this app's own key.
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path == null) {
                            result.error("no_path", "No file was given.", null)
                        } else {
                            installApk(path, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // Null when there is no connection manager or no active network, so Dart keeps what the
    // connectivity plugin said instead of guessing.
    private fun isMetered(): Boolean? =
        try {
            (getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager)?.let {
                if (it.activeNetwork == null) null else it.isActiveNetworkMetered
            }
        } catch (e: SecurityException) {
            null
        }

    private fun openInstallPermission(): String {
        startActivity(
            Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        )
        return "opened"
    }

    // Every failure goes back to Dart as an error code it can explain to the reader, so nothing
    // here can end the app: the platform channel only catches RuntimeException, and an Error such
    // as a missing class would otherwise take the whole process down.
    private fun installApk(path: String, result: MethodChannel.Result) {
        try {
            // Since Android 8 each app is allowed to install apps by the reader, once.
            if (!packageManager.canRequestPackageInstalls()) {
                openInstallPermission()
                result.success("needsPermission")
                return
            }
            val file = File(path)
            if (!file.isFile || file.length() == 0L) {
                result.error("bad_file", "The update file is missing or empty.", null)
                return
            }
            val uri = FileProvider.getUriForFile(this, "$packageName.updates", file)
            startActivity(
                Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, "application/vnd.android.package-archive")
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            )
            result.success("started")
        } catch (e: ActivityNotFoundException) {
            result.error("no_installer", "This phone has no app that can install an update.", null)
        } catch (e: IllegalArgumentException) {
            result.error("bad_file", e.message ?: "The update file could not be shared.", null)
        } catch (e: Throwable) {
            result.error("install_failed", "${e.javaClass.simpleName}: ${e.message}", null)
        }
    }
}
