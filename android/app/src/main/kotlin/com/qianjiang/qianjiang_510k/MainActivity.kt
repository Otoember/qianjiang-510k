package com.qianjiang.qianjiang_510k

import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Build
import android.provider.MediaStore
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.IOException
import kotlin.concurrent.thread

class MainActivity : FlutterActivity() {
    private val photoRequest = 510
    private var pendingPhoto: MethodChannel.Result? = null
    private var byteLimit = 0

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val vault = HostVault(applicationContext)
        val phone by lazy { PhoneIssuer(applicationContext) }
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "qianjiang/host", io.flutter.plugin.common.StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "phoneSeed" -> result.success(phone.seed())
                    "phoneBinding" -> result.success(phone.binding(call.arguments as String))
                    "saveBinding" -> {
                        phone.save(call.arguments as String)
                        result.success(null)
                    }
                    "clock" -> result.success(vault.clock())
                    "read" -> result.success(vault.read())
                    "write" -> {
                        vault.write(call.arguments as String)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("unavailable", "设备授权信息不可用", null)
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "qianjiang/room")
            .setMethodCallHandler { call, result ->
                if (call.method == "keepScreenOn") {
                    val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                    if (call.arguments == true) window.addFlags(flag)
                    else window.clearFlags(flag)
                    result.success(null)
                } else if (call.method == "pickPhoto" && Build.VERSION.SDK_INT >= 33) {
                    if (pendingPhoto != null) {
                        result.error("busy", "Photo picker already open", null)
                        return@setMethodCallHandler
                    }
                    pendingPhoto = result
                    byteLimit = call.arguments as Int
                    try {
                        val picker = Intent(MediaStore.ACTION_PICK_IMAGES).setType("image/*")
                        startActivityForResult(picker, photoRequest)
                    } catch (_: ActivityNotFoundException) {
                        pendingPhoto = null
                        result.notImplemented()
                    }
                } else {
                    result.notImplemented()
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != photoRequest) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val reply = pendingPhoto ?: return
        pendingPhoto = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            reply.success(null)
            return
        }
        val limit = byteLimit
        thread(name = "avatar-read") {
            try {
                val bytes = ByteArrayOutputStream()
                contentResolver.openInputStream(uri)?.use { stream ->
                    val chunk = ByteArray(32768)
                    while (true) {
                        val count = stream.read(chunk)
                        if (count < 0) break
                        if (bytes.size() + count > limit) {
                            reply.error("tooLarge", "Photo exceeds limit", null)
                            return@thread
                        }
                        bytes.write(chunk, 0, count)
                    }
                } ?: throw IOException()
                reply.success(bytes.toByteArray())
            } catch (_: IOException) {
                reply.error("read", "Cannot read photo", null)
            } catch (_: SecurityException) {
                reply.error("access", "Cannot access photo", null)
            }
        }
    }
}
