package dev.koolaid.macrotracker.rewrite

import android.app.Activity
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import java.io.File

@Suppress("DEPRECATION")
fun PackageInfo.code()=if(Build.VERSION.SDK_INT>=28)longVersionCode else versionCode.toLong()

@Suppress("DEPRECATION")
private fun PackageInfo.signer()=requireNotNull(if(Build.VERSION.SDK_INT>=28)
    signingInfo?.apkContentsSigners?.singleOrNull() else signatures?.singleOrNull())

@Suppress("DEPRECATION")
fun Activity.verifiedInstaller(update:Update):Intent{
    val apk=update.download(cacheDir)
    val flags=if(Build.VERSION.SDK_INT>=28)PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
    val current=packageManager.getPackageInfo(packageName,flags)
    val candidate=requireNotNull(packageManager.getPackageArchiveInfo(apk.path,flags))
    require(candidate.packageName==packageName && candidate.code()==update.code.toLong() && candidate.code()>current.code())
    require(current.signer()==candidate.signer())
    val intent = Intent(Intent.ACTION_VIEW).setDataAndType(Uri.parse("content://$packageName.capture/${apk.name}"),apkMime)
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    val handler = packageManager.queryIntentActivities(intent,
        PackageManager.MATCH_DEFAULT_ONLY or PackageManager.MATCH_SYSTEM_ONLY)
        .mapNotNull { it.activityInfo }
        .filter {
            it.exported && it.enabled && it.applicationInfo.enabled &&
                (packageManager.checkPermission("android.permission.INSTALL_PACKAGES", it.packageName) == PackageManager.PERMISSION_GRANTED ||
                    packageManager.checkSignatures("android", it.packageName) == PackageManager.SIGNATURE_MATCH)
        }
        .single()
    return intent.setClassName(handler.packageName, handler.name)
}

const val apkMime="application/vnd.android.package-archive"
fun updateFile(dir:File,uri:Uri):File{
    val name=requireNotNull(uri.lastPathSegment)
    require(name.matches(Regex("update-[0-9a-f]{64}[.]apk")) && uri==Uri.parse("content://${captureUri.authority}/$name"))
    return File(dir,name)
}
