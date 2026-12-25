package dev.iperfgui.iperf_gui

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.net.wifi.WifiManager
import android.os.Build
import android.provider.Settings
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val io = Executors.newSingleThreadExecutor()
    private val saveRequest = 49201
    private var pending: Pair<ByteArray, MethodChannel.Result>? = null
    private val reports get() = File(cacheDir, "shared-reports")
    private var multicast: WifiManager.MulticastLock? = null
    private var permissionRequest: MethodChannel.Result? = null

    override fun onRequestPermissionsResult(
        requestCode: Int, permissions: Array<out String>, grantResults: IntArray
    ) {
        if (requestCode == 49202) {
            permissionRequest?.success(TaskService.allowed(this))
            permissionRequest = null
        } else {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }

    private fun releaseMulticast() {
        multicast?.let { if (it.isHeld) it.release() }
        multicast = null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val tasks = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "iperf_gui/tasks")
        TaskService.events = tasks
        tasks.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "sync" -> {
                        val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                        val keepScreen = call.argument<Boolean>("screen") == true
                        if (keepScreen != (window.attributes.flags and flag != 0)) {
                            if (keepScreen) window.addFlags(flag) else window.clearFlags(flag)
                        }
                        val task = if (call.argument<Boolean>("background") == true) {
                            TaskNotice(
                                requireNotNull(call.argument<String>("token")),
                                requireNotNull(call.argument<String>("status")),
                                requireNotNull(call.argument<String>("stop")),
                                requireNotNull(call.argument<String>("channel")),
                                requireNotNull(call.argument<Int>("progress"))
                            )
                        } else null
                        TaskService.update(this, task, result)
                    }
                    "permission" -> {
                        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(
                                android.Manifest.permission.POST_NOTIFICATIONS
                            ) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                            check(permissionRequest == null)
                            permissionRequest = result
                            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 49202)
                        } else result.success(TaskService.allowed(this))
                    }
                    "settings" -> {
                        if (Build.VERSION.SDK_INT >= 26) {
                            startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
                        } else {
                            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                android.net.Uri.parse("package:$packageName")))
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                if (permissionRequest === result) permissionRequest = null
                result.error("unavailable", null, null)
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "iperf_gui/lan")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "acquire" -> if (multicast == null) {
                            val wifi = applicationContext.getSystemService(WIFI_SERVICE) as? WifiManager
                            multicast = wifi?.createMulticastLock("iperf_gui:discovery")?.apply {
                                setReferenceCounted(false)
                                acquire()
                            }
                        }
                        "release" -> releaseMulticast()
                        else -> return@setMethodCallHandler result.notImplemented()
                    }
                    result.success(null)
                } catch (_: Exception) {
                    result.error("unavailable", null, null)
                }
            }
        io.execute { purgeOldReports() }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "iperf_gui/reports")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "sendText" -> send(Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, requireNotNull(call.argument<String>("text")))
                        }, result)
                        "sendFile", "save" -> {
                            val name = requireNotNull(call.argument<String>("name"))
                            require(name.matches(Regex("Duplex-[0-9-]+[.](csv|json|png|txt)")))
                            val bytes = requireNotNull(call.argument<ByteArray>("bytes"))
                            val mime = requireNotNull(call.argument<String>("mime"))
                            if (call.method == "sendFile") {
                                shareFile(name, mime, bytes, result)
                            } else {
                                check(pending == null)
                                val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                    addCategory(Intent.CATEGORY_OPENABLE)
                                    type = mime
                                    putExtra(Intent.EXTRA_TITLE, name)
                                }
                                startActivityForResult(intent, saveRequest)
                                pending = bytes to result
                            }
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    result.error("unavailable", null, null)
                }
            }
    }

    private fun purgeOldReports() {
        val cutoff = System.currentTimeMillis() - 24 * 60 * 60 * 1000L
        reports.listFiles()?.filter { it.isFile && it.lastModified() < cutoff }?.forEach { it.delete() }
    }

    private fun send(intent: Intent, result: MethodChannel.Result) {
        try {
            startActivity(Intent.createChooser(intent, null))
            // The chooser took the request. The user can still cancel it.
            result.success(true)
        } catch (_: Exception) {
            result.error("share", null, null)
        }
    }

    private fun shareFile(name: String, mime: String, bytes: ByteArray, result: MethodChannel.Result) {
        io.execute {
            try {
                purgeOldReports()
                reports.mkdirs()
                val file = File(reports, name)
                check(file.createNewFile())
                file.writeBytes(bytes)
                val uri = FileProvider.getUriForFile(this, "$packageName.reports", file)
                val intent = Intent(Intent.ACTION_SEND).apply {
                    type = mime
                    putExtra(Intent.EXTRA_STREAM, uri)
                    clipData = ClipData.newRawUri(name, uri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                runOnUiThread {
                    if (!isFinishing && !isDestroyed) send(intent, result)
                    else result.success(false)
                }
            } catch (_: Exception) {
                result.error("share", null, null)
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != saveRequest) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val (bytes, result) = pending ?: return
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK) {
            result.success(false)
            return
        }
        io.execute {
            try {
                checkNotNull(contentResolver.openOutputStream(requireNotNull(uri), "wt")).use {
                    it.write(bytes)
                }
                result.success(true)
            } catch (_: Exception) {
                result.error("write", null, null)
            }
        }
    }

    override fun onStop() {
        releaseMulticast()
        super.onStop()
    }

    override fun onDestroy() {
        TaskService.events = null
        TaskService.update(this, null, null)
        releaseMulticast()
        io.shutdown()
        super.onDestroy()
    }
}
