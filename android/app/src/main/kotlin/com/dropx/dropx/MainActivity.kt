package com.dropx.dropx

import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.BitmapDrawable
import android.graphics.drawable.Drawable
import android.location.LocationManager
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Environment
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.Executors

class MainActivity: FlutterActivity() {
    private val CHANNEL = "com.dropx/apps"
    private val executor = Executors.newSingleThreadExecutor()
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getInstalledApps" -> {
                    val includeSystem = call.argument<Boolean>("includeSystem") ?: true
                    executor.execute {
                        try {
                            val apps = getInstalledAppsList(includeSystem)
                            runOnUiThread {
                                result.success(apps)
                            }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("ERROR", e.message, null)
                            }
                        }
                    }
                }
                "getAppIcon" -> {
                    val packageName = call.argument<String>("packageName")
                    if (packageName == null) {
                        result.error("INVALID_ARGS", "Package name is required", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        try {
                            val iconBytes = getAppIconBytes(packageName)
                            runOnUiThread {
                                result.success(iconBytes)
                            }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.success(null)
                            }
                        }
                    }
                }
                "scanDeviceApks" -> {
                    executor.execute {
                        try {
                            val apks = scanApkFiles()
                            runOnUiThread {
                                result.success(apks)
                            }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("ERROR", e.message, null)
                            }
                        }
                    }
                }
                "scanDeviceDocuments" -> {
                    executor.execute {
                        try {
                            val docs = scanDocumentFiles()
                            runOnUiThread {
                                result.success(docs)
                            }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("ERROR", e.message, null)
                            }
                        }
                    }
                }
                "isWifiEnabled" -> {
                    try {
                        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                        result.success(wm?.isWifiEnabled == true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "scanMediaFile" -> {
                    val path = call.argument<String>("path")
                    if (path != null) {
                        try {
                            android.media.MediaScannerConnection.scanFile(
                                applicationContext,
                                arrayOf(path),
                                null,
                                null
                            )
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    } else {
                        result.success(false)
                    }
                }
                "getAvailableStorageBytes" -> {
                    val path = call.argument<String>("path")
                    try {
                        val targetPath = if (path != null && File(path).exists()) {
                            path
                        } else {
                            filesDir.absolutePath
                        }
                        val stat = android.os.StatFs(targetPath)
                        result.success(stat.availableBytes)
                    } catch (e: Exception) {
                        result.success(-1L)
                    }
                }
                "acquireMulticastLock" -> {
                    try {
                        if (multicastLock == null) {
                            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                            multicastLock = wm?.createMulticastLock("DropXDiscoveryLock")?.apply {
                                setReferenceCounted(true)
                                acquire()
                            }
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "releaseMulticastLock" -> {
                    try {
                        multicastLock?.let {
                            if (it.isHeld) it.release()
                        }
                        multicastLock = null
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "isHotspotEnabled" -> {
                    var isAp = false
                    try {
                        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                        val method = wm?.javaClass?.getDeclaredMethod("isWifiApEnabled")
                        method?.isAccessible = true
                        isAp = method?.invoke(wm) as? Boolean ?: false
                    } catch (_: Exception) {}

                    if (!isAp) {
                        try {
                            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                            val stateMethod = wm?.javaClass?.getDeclaredMethod("getWifiApState")
                            stateMethod?.isAccessible = true
                            val state = stateMethod?.invoke(wm) as? Int ?: 0
                            if (state == 13) isAp = true
                        } catch (_: Exception) {}
                    }

                    if (!isAp) {
                        try {
                            val interfaces = java.net.NetworkInterface.getNetworkInterfaces()
                            while (interfaces != null && interfaces.hasMoreElements()) {
                                val iface = interfaces.nextElement()
                                val name = iface.name.lowercase()
                                if (iface.isUp && (name.contains("ap") || name.contains("softap") || name.contains("swlan") || name.contains("rndis") || name.contains("tether"))) {
                                    val addrs = iface.inetAddresses
                                    while (addrs.hasMoreElements()) {
                                        val addr = addrs.nextElement()
                                        if (addr is java.net.Inet4Address && !addr.isLoopbackAddress) {
                                            isAp = true
                                            break
                                        }
                                    }
                                }
                                if (isAp) break
                            }
                        } catch (_: Exception) {}
                    }
                    result.success(isAp)
                }
                "isLocationEnabled" -> {
                    try {
                        val lm = applicationContext.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
                        val isGps = lm?.isProviderEnabled(LocationManager.GPS_PROVIDER) ?: false
                        val isNetwork = lm?.isProviderEnabled(LocationManager.NETWORK_PROVIDER) ?: false
                        result.success(isGps || isNetwork)
                    } catch (e: Exception) {
                        result.success(true)
                    }
                }
                "openLocationSettings" -> {
                    try {
                        val intent = Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)
                        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ERROR", e.message, null)
                    }
                }
                "openWifiSettings" -> {
                    try {
                        val intent = Intent(Settings.ACTION_WIFI_SETTINGS)
                        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        try {
                            val intent = Intent(Settings.ACTION_SETTINGS)
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (ex: Exception) {
                            result.error("ERROR", ex.message, null)
                        }
                    }
                }
                "getWifiGatewayIp" -> {
                    try {
                        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                        val dhcp = wm?.dhcpInfo
                        if (dhcp != null && dhcp.gateway != 0) {
                            val ip = String.format(
                                "%d.%d.%d.%d",
                                (dhcp.gateway and 0xff),
                                (dhcp.gateway shr 8 and 0xff),
                                (dhcp.gateway shr 16 and 0xff),
                                (dhcp.gateway shr 24 and 0xff)
                            )
                            result.success(ip)
                        } else {
                            result.success(null)
                        }
                    } catch (e: Exception) {
                        result.success(null)
                    }
                }
                "scanNearbyWifi" -> {
                    try {
                        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
                        val list = ArrayList<Map<String, Any>>()
                        if (wm != null) {
                            @Suppress("DEPRECATION")
                            val scanResults = wm.scanResults
                            for (scan in scanResults) {
                                val ssid = scan.SSID ?: ""
                                if (ssid.isNotEmpty()) {
                                    val map = HashMap<String, Any>()
                                    map["ssid"] = ssid
                                    map["bssid"] = scan.BSSID ?: ""
                                    map["level"] = scan.level
                                    map["frequency"] = scan.frequency
                                    list.add(map)
                                }
                            }
                        }
                        result.success(list)
                    } catch (e: Exception) {
                        result.success(emptyList<Map<String, Any>>())
                    }
                }
                "openHotspotSettings" -> {
                    var opened = false
                    try {
                        val intent = Intent()
                        intent.setClassName("com.android.settings", "com.android.settings.TetherSettings")
                        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(intent)
                        opened = true
                    } catch (_: Exception) {}

                    if (!opened) {
                        try {
                            val intent = Intent("android.settings.TETHER_SETTINGS")
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            opened = true
                        } catch (_: Exception) {}
                    }

                    if (!opened) {
                        try {
                            val intent = Intent(Settings.ACTION_WIRELESS_SETTINGS)
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            opened = true
                        } catch (_: Exception) {}
                    }

                    if (!opened) {
                        try {
                            val intent = Intent(Settings.ACTION_SETTINGS)
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            opened = true
                        } catch (ex: Exception) {
                            result.error("ERROR", ex.message, null)
                            return@setMethodCallHandler
                        }
                    }
                    result.success(opened)
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    private fun getInstalledAppsList(includeSystem: Boolean): List<Map<String, Any>> {
        val pm = packageManager
        val packages = pm.getInstalledPackages(0)
        val appList = ArrayList<Map<String, Any>>()

        for (packageInfo in packages) {
            val appInfo = packageInfo.applicationInfo ?: continue
            val isSystem = (appInfo.flags and ApplicationInfo.FLAG_SYSTEM) != 0

            if (!includeSystem && isSystem) {
                continue
            }

            // Exclude our own app from selection to avoid recursion
            if (packageInfo.packageName == applicationContext.packageName) {
                continue
            }

            val appFile = File(appInfo.sourceDir)
            if (!appFile.exists()) continue

            val appName = pm.getApplicationLabel(appInfo).toString()
            val map = HashMap<String, Any>()
            map["name"] = appName
            map["packageName"] = packageInfo.packageName
            map["apkPath"] = appInfo.sourceDir
            map["size"] = appFile.length()
            map["isSystem"] = isSystem
            map["version"] = packageInfo.versionName ?: ""

            appList.add(map)
        }

        // Sort alphabetically by app name
        appList.sortBy { (it["name"] as? String)?.lowercase() ?: "" }
        return appList
    }

    private fun getAppIconBytes(packageName: String): ByteArray? {
        val pm = packageManager
        val iconDrawable = pm.getApplicationIcon(packageName)
        val bitmap = drawableToBitmap(iconDrawable) ?: return null

        val stream = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 90, stream)
        return stream.toByteArray()
    }

    private fun drawableToBitmap(drawable: Drawable): Bitmap? {
        if (drawable is BitmapDrawable) {
            return drawable.bitmap
        }
        val width = if (drawable.intrinsicWidth > 0) drawable.intrinsicWidth else 96
        val height = if (drawable.intrinsicHeight > 0) drawable.intrinsicHeight else 96
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        drawable.setBounds(0, 0, canvas.width, canvas.height)
        drawable.draw(canvas)
        return bitmap
    }

    private fun scanApkFiles(): List<Map<String, Any>> {
        val results = ArrayList<Map<String, Any>>()
        val storageRoots = arrayOf(
            Environment.getExternalStorageDirectory(),
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOCUMENTS),
            File("/storage/emulated/0/Download"),
            File("/storage/emulated/0/Downloads"),
            File("/storage/emulated/0/Telegram/Telegram Documents")
        )

        val visitedPaths = HashSet<String>()

        fun scanDir(dir: File, depth: Int) {
            if (depth > 3 || !dir.exists() || !dir.isDirectory) return
            val files = dir.listFiles() ?: return
            for (f in files) {
                if (f.isDirectory) {
                    if (!f.name.startsWith(".")) {
                        scanDir(f, depth + 1)
                    }
                } else if (f.isFile && f.name.lowercase().endsWith(".apk")) {
                    if (visitedPaths.add(f.absolutePath)) {
                        val map = HashMap<String, Any>()
                        map["name"] = f.name
                        map["path"] = f.absolutePath
                        map["size"] = f.length()
                        results.add(map)
                    }
                }
            }
        }

        for (root in storageRoots) {
            if (root != null && root.exists()) {
                scanDir(root, 0)
            }
        }

        return results
    }

    private fun scanDocumentFiles(): List<Map<String, Any>> {
        val results = ArrayList<Map<String, Any>>()
        val storageRoots = arrayOf(
            Environment.getExternalStorageDirectory(),
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOCUMENTS),
            File("/storage/emulated/0/Download"),
            File("/storage/emulated/0/Downloads"),
            File("/storage/emulated/0/Documents"),
            File("/storage/emulated/0/Telegram/Telegram Documents"),
            File("/storage/emulated/0/WhatsApp/Media/WhatsApp Documents"),
            File("/storage/emulated/0/Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Documents")
        )

        val docExtensions = hashSetOf(
            "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx",
            "txt", "csv", "rtf", "epub", "odt", "ods", "odp",
            "zip", "rar", "7z", "tar", "gz", "json", "xml", "html", "htm", "md"
        )

        val visitedPaths = HashSet<String>()

        fun scanDir(dir: File, depth: Int) {
            if (depth > 4 || !dir.exists() || !dir.isDirectory) return
            val files = dir.listFiles() ?: return
            for (f in files) {
                if (f.isDirectory) {
                    if (!f.name.startsWith(".") && !f.name.equals("Android", ignoreCase = true)) {
                        scanDir(f, depth + 1)
                    }
                } else if (f.isFile) {
                    val dotIdx = f.name.lastIndexOf('.')
                    if (dotIdx != -1) {
                        val ext = f.name.substring(dotIdx + 1).lowercase()
                        if (docExtensions.contains(ext) && visitedPaths.add(f.absolutePath)) {
                            val map = HashMap<String, Any>()
                            map["name"] = f.name
                            map["path"] = f.absolutePath
                            map["size"] = f.length()
                            map["modified"] = f.lastModified()
                            results.add(map)
                        }
                    }
                }
            }
        }

        for (root in storageRoots) {
            if (root != null && root.exists()) {
                scanDir(root, 0)
            }
        }

        return results
    }

    override fun onDestroy() {
        try {
            multicastLock?.let {
                if (it.isHeld) it.release()
            }
            multicastLock = null
        } catch (_: Exception) {}
        super.onDestroy()
    }
}
