package org.macrotracker.macro_tracker

import android.content.ClipData
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.security.MessageDigest
import java.util.concurrent.Executors

/** One process-wide worker; all activity and method-channel access is on main. */
internal object UpdateBridge {
    private val gate = UpdateGate()
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private val owners = ResumedOwner<MainActivity>()
    private const val APK_MIME = "application/vnd.android.package-archive"

    private fun requireMain() = check(Looper.myLooper() == Looper.getMainLooper())
    fun resumed(activity: MainActivity) { requireMain(); owners.resume(activity) }
    fun paused(activity: MainActivity) { requireMain(); owners.pause(activity) }
    private fun resumedActivity(): MainActivity? {
        requireMain()
        val activity = owners.get() ?: return null
        return if (activity.isFinishing || activity.isDestroyed) null else activity
    }
    private fun hasPermission(app: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O || app.packageManager.canRequestPackageInstalls()

    fun handle(context: Context, call: MethodCall, result: MethodChannel.Result) {
        requireMain()
        val app = context.applicationContext
        when (call.method) {
            "getInstalledVersionCode" -> try {
                val installed = version(installedInfo(app, 0))
                if (installed !in 0..Int.MAX_VALUE.toLong()) throw IllegalStateException()
                result.success(installed.toInt())
            } catch (_: Exception) { result.error("installed_version_unavailable", "Unable to read installed version.", null) }
            "openInstallPermissionSettings" -> try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val activity = resumedActivity() ?: throw IllegalStateException()
                    activity.startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${app.packageName}")))
                }
                result.success(null)
            } catch (_: Exception) { result.error("settings_unavailable", "Unable to open install permission settings.", null) }
            "downloadAndInstall" -> start(app, call.arguments, result)
            "cancelPendingUpdate" -> result.error("cancel_unavailable", "Downloads cannot be canceled here. Finish or cancel any installer in Android, then retry.", null)
            "lastInstallerFailure", "dismissInstallerFailure" -> result.success(null)
            else -> result.notImplemented()
        }
    }

    private fun cache(app: Context) = HandoffCache(File(app.cacheDir, "updates-handoff"), File(app.cacheDir, "updates-handoff-parts"), { file ->
        try { android.system.OsConstants.S_ISLNK(android.system.Os.lstat(file.absolutePath).st_mode) }
        catch (e: android.system.ErrnoException) { if (e.errno == android.system.OsConstants.ENOENT) false else throw e }
    }, { file ->
        val fd = android.system.Os.open(file.absolutePath, android.system.OsConstants.O_WRONLY or
            android.system.OsConstants.O_CREAT or android.system.OsConstants.O_EXCL or android.system.OsConstants.O_NOFOLLOW, 0x180)
        val stream = FileOutputStream(fd)
        HandoffCache.Opened(stream,
            discardFailedBytes = { android.system.Os.ftruncate(fd, 0L) },
            cleanupFailedCopy = {
                // Only called for a failed copy in the non-provider directory,
                // while the exclusively-created descriptor is still open.
                val own = android.system.Os.fstat(fd)
                val current = android.system.Os.lstat(file.absolutePath)
                if (android.system.OsConstants.S_ISREG(current.st_mode) &&
                    own.st_dev == current.st_dev && own.st_ino == current.st_ino) {
                    android.system.Os.remove(file.absolutePath)
                }
            }) { stream.fd.sync() }
    }, fingerprint = { file ->
        val stat = android.system.Os.lstat(file.absolutePath)
        if (!android.system.OsConstants.S_ISREG(stat.st_mode)) throw IOException("Update is not a regular file")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            listOf(stat.st_dev, stat.st_ino, stat.st_size, stat.st_mtim.tv_sec, stat.st_mtim.tv_nsec,
                stat.st_ctim.tv_sec, stat.st_ctim.tv_nsec)
        } else {
            listOf(stat.st_dev, stat.st_ino, stat.st_size, stat.st_mtime, stat.st_ctime, file.lastModified())
        }
    }, stageIdentity = { file ->
        val stat = android.system.Os.lstat(file.absolutePath)
        if (!android.system.OsConstants.S_ISREG(stat.st_mode)) throw IOException("Stage is not a regular file")
        "${stat.st_dev}:${stat.st_ino}"
    })

    private fun start(app: Context, args: Any?, result: MethodChannel.Result) {
        try {
            val installed = version(installedInfo(app, 0))
            when (gate.start(args, installed, hasPermission(app)) { request -> worker.execute { prepare(app, request, result) } }) {
                "invalid_request" -> result.error("invalid_request", "Invalid update request.", null)
                "update_in_progress" -> result.error("update_in_progress", "Another update is already running; wait for it to finish.", null)
                "download_in_progress" -> result.success(mapOf("status" to "download_in_progress"))
                "permission_required" -> result.success(mapOf("status" to "permission_required"))
                "scheduled" -> Unit
            }
        } catch (_: Exception) { result.error("update_unavailable", "Unable to start update.", null) }
    }

    private fun prepare(app: Context, request: UpdateRequest, result: MethodChannel.Result) {
        try {
            val store = cache(app)
            val prepared = store.prepare(request, { req, output -> UpdateDownloader().download(req, output) }) { file, expected ->
                verifyArchive(app, file, expected)
            }
            // Revoke ordinary writes through the published pathname before the
            // last worker-side hash. Same UID code can chmod it again, so this
            // is not a boundary against a malicious process sharing our UID.
            val readFd = android.system.Os.open(prepared.absolutePath,
                android.system.OsConstants.O_RDONLY or android.system.OsConstants.O_NOFOLLOW, 0)
            try {
                if (!android.system.OsConstants.S_ISREG(android.system.Os.fstat(readFd).st_mode)) throw IOException("Invalid update file")
                android.system.Os.fchmod(readFd, 0x100) // 0400
            } finally { android.system.Os.close(readFd) }
            if (!store.recheckForHandoff(prepared, request)) throw IOException("Update changed before handoff")
            main.post {
                try {
                    val status = InstallerHandoff.launch(
                        permission = { hasPermission(app) },
                        foreground = { resumedActivity() != null },
                        available = { store.available(prepared, request) },
                        resolve = { resolveInstaller(app, prepared) },
                        start = { handler ->
                            val activity = resumedActivity() ?: throw IllegalStateException("Activity no longer resumed")
                            val intent = installerIntent(app, prepared)
                            intent.component = ComponentName.unflattenFromString(handler.component)
                                ?: throw IllegalStateException("Invalid installer component")
                            activity.startActivity(intent)
                        })
                    result.success(mapOf("status" to status))
                } catch (_: InstallerHandoff.NoTrustedInstaller) {
                    result.error("installer_unavailable", "No unambiguous trusted system package installer is available. Enable a system installer and retry.", null)
                } catch (_: IOException) {
                    result.error("cache_unavailable", "The verified APK is no longer available in cache. Retry the download.", null)
                } catch (_: Exception) {
                    result.error("installer_unavailable", "Android could not open the installer. Retry; if an installer appeared, finish or cancel it in Android.", null)
                } finally { gate.finish() }
            }
        } catch (e: Exception) {
            main.post {
                gate.finish()
                when (e) {
                    is ArchiveMismatch -> result.error("archive_invalid", "Update package identity, signer, or version is invalid.", null)
                    is IOException, is android.system.ErrnoException -> result.error("download_failed", "Unable to download or save the update. Check network access and free device storage, then retry.", null)
                    else -> result.error("download_failed", "Unable to verify or prepare update. Check free device storage and retry.", null)
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun installerIntent(app: Context, file: File): Intent {
        val uri = FileProvider.getUriForFile(app, "${app.packageName}.update_file_provider", file)
        return Intent(Intent.ACTION_INSTALL_PACKAGE).setDataAndType(uri, APK_MIME)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            .apply { clipData = ClipData.newRawUri("update", uri) }
    }

    @Suppress("DEPRECATION")
    private fun resolveInstaller(app: Context, file: File): InstallerHandoff.Handler? {
        val pm = app.packageManager
        val query = installerIntent(app, file)
        val handlers = pm.queryIntentActivities(query, PackageManager.MATCH_DEFAULT_ONLY).mapNotNull { info ->
            val activity = info.activityInfo ?: return@mapNotNull null
            val application = activity.applicationInfo ?: return@mapNotNull null
            val name = ComponentName(activity.packageName, activity.name).flattenToString()
            val system = application.flags and (ApplicationInfo.FLAG_SYSTEM or ApplicationInfo.FLAG_UPDATED_SYSTEM_APP) != 0
            // Being preinstalled is not proof of being the package installer. Both
            // checks are available back to API 24; fail closed if PM cannot decide.
            val authority = try {
                pm.checkPermission("android.permission.INSTALL_PACKAGES", activity.packageName) == PackageManager.PERMISSION_GRANTED ||
                    pm.checkSignatures("android", activity.packageName) == PackageManager.SIGNATURE_MATCH
            } catch (_: Exception) { false }
            InstallerHandoff.Handler(name, system, activity.exported, activity.enabled && application.enabled, authority)
        }
        val resolved = pm.resolveActivity(query, PackageManager.MATCH_DEFAULT_ONLY)?.activityInfo
        val default = resolved?.let { ComponentName(it.packageName, it.name).flattenToString() }
        return InstallerHandoff.select(handlers, default)
    }

    @Suppress("DEPRECATION")
    private fun installedInfo(app: Context, flags: Int): PackageInfo = app.packageManager.getPackageInfo(app.packageName, flags)
    @Suppress("DEPRECATION")
    private fun version(info: PackageInfo): Long = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode else info.versionCode.toLong() and 0xffffffffL
    private fun digests(signatures: Array<Signature>?): Set<String>? = signatures?.map { signature ->
        UpdateSecurity.hex(MessageDigest.getInstance("SHA-256").digest(signature.toByteArray()))
    }?.toSet()
    @Suppress("DEPRECATION")
    private fun signers(info: PackageInfo, archive: Boolean): Set<String> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return digests(info.signatures) ?: emptySet()
        val modern = info.signingInfo?.let { digests(it.apkContentsSigners) ?: emptySet() }
        return UpdateSecurity.selectSigners(modern, digests(info.signatures), archive)
    }
    @Suppress("DEPRECATION")
    private fun verifyArchive(app: Context, file: File, expectedVersion: Int) {
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) PackageManager.GET_SIGNING_CERTIFICATES or PackageManager.GET_SIGNATURES else PackageManager.GET_SIGNATURES
        val installed = installedInfo(app, flags)
        val archive = app.packageManager.getPackageArchiveInfo(file.absolutePath, flags) ?: throw ArchiveMismatch()
        if (!UpdateSecurity.validArchive(app.packageName, archive.packageName, version(installed), version(archive), expectedVersion, signers(installed, false), signers(archive, true))) throw ArchiveMismatch()
    }
    private class ArchiveMismatch : Exception()
}
