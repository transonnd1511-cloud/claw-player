package com.clawmedia.claw_media

import android.app.PictureInPictureParams
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Rational
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var deviceControlChannel: MethodChannel? = null
    private var autoPipOnLeave: Boolean = false
    private var pipAspectWidth: Int = 16
    private var pipAspectHeight: Int = 9

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.clawmedia.claw_media/app_updater"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "installApk" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Missing APK path", null)
                        return@setMethodCallHandler
                    }
                    try {
                        val status = installApk(path)
                        result.success(status)
                    } catch (e: Exception) {
                        result.error("INSTALL_FAILED", e.message, null)
                    }
                }
                "getSupportedAbis" -> {
                    result.success(Build.SUPPORTED_ABIS.toList())
                }
                else -> result.notImplemented()
            }
        }

        deviceControlChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.clawmedia.claw_media/device_control"
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "isPipSupported" -> {
                        result.success(isPipSupported())
                    }
                    "enterPip" -> {
                        val width = call.argument<Int>("aspectWidth") ?: pipAspectWidth
                        val height = call.argument<Int>("aspectHeight") ?: pipAspectHeight
                        result.success(enterPip(width, height))
                    }
                    "setAutoPipOnLeave" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        val width = call.argument<Int>("aspectWidth") ?: 16
                        val height = call.argument<Int>("aspectHeight") ?: 9
                        autoPipOnLeave = enabled
                        pipAspectWidth = width.coerceAtLeast(1)
                        pipAspectHeight = height.coerceAtLeast(1)
                        updateAutoPipParams()
                        result.success(true)
                    }
                    "setKeepScreenOn" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        runOnUiThread {
                            if (enabled) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            }
                        }
                        result.success(true)
                    }
                    "updateMediaSession" -> {
                        val title = call.argument<String>("title") ?: "Claw Media"
                        val subtitle = call.argument<String>("subtitle") ?: ""
                        val isPlaying = call.argument<Boolean>("isPlaying") ?: false
                        val positionMs = (call.argument<Number>("positionMs")?.toLong() ?: 0L)
                        val durationMs = (call.argument<Number>("durationMs")?.toLong() ?: 0L)
                        val speed = (call.argument<Number>("speed")?.toFloat() ?: 1.0f)
                        MediaPlaybackService.startOrUpdate(
                            this,
                            title = title,
                            subtitle = subtitle,
                            isPlaying = isPlaying,
                            positionMs = positionMs,
                            durationMs = durationMs,
                            speed = speed
                        )
                        result.success(true)
                    }
                    "stopMediaSession" -> {
                        MediaPlaybackService.stop(this)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        MediaPlaybackService.onMediaActionListener = { action, positionMs ->
            runOnUiThread {
                deviceControlChannel?.invokeMethod(
                    "onMediaAction",
                    mapOf(
                        "action" to action,
                        "positionMs" to positionMs
                    )
                )
            }
        }
    }

    private fun isPipSupported(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return false
        }
        return packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)
    }

    private fun buildPipParams(width: Int, height: Int, autoEnter: Boolean): PictureInPictureParams? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return null
        }
        val safeW = width.coerceAtLeast(1)
        val safeH = height.coerceAtLeast(1)
        val builder = PictureInPictureParams.Builder()
            .setAspectRatio(Rational(safeW, safeH))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            builder.setAutoEnterEnabled(autoEnter)
        }
        return builder.build()
    }

    private fun updateAutoPipParams() {
        if (!isPipSupported()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val params = buildPipParams(pipAspectWidth, pipAspectHeight, autoPipOnLeave) ?: return
            try {
                setPictureInPictureParams(params)
            } catch (_: Exception) {
            }
        }
    }

    private fun enterPip(width: Int, height: Int): Boolean {
        if (!isPipSupported()) return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val params = buildPipParams(width, height, autoPipOnLeave) ?: return false
            return try {
                enterPictureInPictureMode(params)
            } catch (_: Exception) {
                false
            }
        }
        return false
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (autoPipOnLeave && isPipSupported() && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            enterPip(pipAspectWidth, pipAspectHeight)
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        deviceControlChannel?.invokeMethod("onPipModeChanged", isInPictureInPictureMode)
    }

    private fun installApk(apkPath: String): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            val settingsIntent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName")
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(settingsIntent)
            return "permission_required"
        }

        val apkFile = File(apkPath)
        val contentUri = FileProvider.getUriForFile(
            this,
            "$packageName.fileprovider",
            apkFile
        )
        val installIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(contentUri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(installIntent)
        return "started"
    }
}
