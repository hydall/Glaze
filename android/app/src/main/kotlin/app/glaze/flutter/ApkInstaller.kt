package app.glaze.flutter

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/// Shares Glaze's update folder with the system installer. A subclass, not
/// FileProvider itself: plugins declare their own FileProvider, and two
/// <provider> entries with the same class name collide in the merged manifest.
class UpdateFileProvider : FileProvider()

/// Installs an update APK the Dart side downloaded and verified
/// (lib/core/services/installer_update/android_apk_installer.dart).
///
/// The APK sits in `cache/updates`, which only [UpdateFileProvider] shares, and
/// only for the one install intent it is granted to. Android then asks the
/// reader to allow installs from Glaze (once), confirms the update, and refuses
/// an APK signed with a different key.
object ApkInstaller {
    const val CHANNEL = "app.glaze.flutter/apk_installer"
    private const val DIR = "updates"

    fun updatesDir(context: Context): File = File(context.cacheDir, DIR)

    /// Deletes APKs left by an earlier session. Called on every start: if an
    /// update was installed, this process is the new version and the file is
    /// spent; if it was not, it is downloaded again next time.
    fun clearLeftovers(context: Context) {
        Thread {
            try {
                updatesDir(context).deleteRecursively()
            } catch (e: Exception) {
                // The cache folder is the system's to clear as well.
            }
        }.start()
    }

    fun handle(activity: Activity, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "supportedAbis" -> result.success(Build.SUPPORTED_ABIS.toList())
            "downloadDir" -> {
                val dir = updatesDir(activity)
                dir.mkdirs()
                result.success(dir.absolutePath)
            }
            "install" -> install(activity, call.argument<String>("path"), result)
            else -> result.notImplemented()
        }
    }

    private fun install(activity: Activity, path: String?, result: MethodChannel.Result) {
        val dir = updatesDir(activity).canonicalFile
        val file = path?.let { File(it).canonicalFile }
        // Only a file the updater itself saved is ever handed over.
        if (file == null || file.parentFile != dir || !file.isFile || !file.name.endsWith(".apk")) {
            result.error("bad_path", "not an update APK: $path", null)
            return
        }
        try {
            val uri = FileProvider.getUriForFile(
                activity,
                "${activity.packageName}.updates",
                file
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            result.success(null)
        } catch (e: ActivityNotFoundException) {
            result.error("no_installer", e.message, null)
        } catch (e: IllegalArgumentException) {
            result.error("provider", e.message, null)
        }
    }
}
