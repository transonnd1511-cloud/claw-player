package com.clawmedia.claw_media

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.IBinder

class MediaPlaybackService : Service() {
    companion object {
        private const val CHANNEL_ID = "claw_media_playback"
        private const val NOTIFICATION_ID = 4102

        const val ACTION_UPDATE = "com.clawmedia.claw_media.action.UPDATE"
        const val ACTION_STOP_SERVICE = "com.clawmedia.claw_media.action.STOP_SERVICE"
        const val ACTION_PLAY = "com.clawmedia.claw_media.action.PLAY"
        const val ACTION_PAUSE = "com.clawmedia.claw_media.action.PAUSE"
        const val ACTION_PREVIOUS = "com.clawmedia.claw_media.action.PREVIOUS"
        const val ACTION_NEXT = "com.clawmedia.claw_media.action.NEXT"
        const val ACTION_CLOSE = "com.clawmedia.claw_media.action.CLOSE"

        const val EXTRA_TITLE = "title"
        const val EXTRA_SUBTITLE = "subtitle"
        const val EXTRA_IS_PLAYING = "isPlaying"
        const val EXTRA_POSITION_MS = "positionMs"
        const val EXTRA_DURATION_MS = "durationMs"
        const val EXTRA_SPEED = "speed"

        var onMediaActionListener: ((String, Long?) -> Unit)? = null

        fun startOrUpdate(
            context: Context,
            title: String,
            subtitle: String,
            isPlaying: Boolean,
            positionMs: Long,
            durationMs: Long,
            speed: Float
        ) {
            val intent = Intent(context, MediaPlaybackService::class.java).apply {
                action = ACTION_UPDATE
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_SUBTITLE, subtitle)
                putExtra(EXTRA_IS_PLAYING, isPlaying)
                putExtra(EXTRA_POSITION_MS, positionMs)
                putExtra(EXTRA_DURATION_MS, durationMs)
                putExtra(EXTRA_SPEED, speed)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, MediaPlaybackService::class.java))
        }
    }

    private var mediaSession: MediaSession? = null
    private var currentTitle: String = "Claw Media"
    private var currentSubtitle: String = ""
    private var currentIsPlaying: Boolean = false
    private var currentPositionMs: Long = 0L
    private var currentDurationMs: Long = 0L
    private var currentSpeed: Float = 1.0f

    override fun onCreate() {
        super.onCreate()
        ensureChannel()
        mediaSession = MediaSession(this, "ClawMediaSession").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() {
                    onMediaActionListener?.invoke("play", null)
                }

                override fun onPause() {
                    onMediaActionListener?.invoke("pause", null)
                }

                override fun onSkipToNext() {
                    onMediaActionListener?.invoke("next", null)
                }

                override fun onSkipToPrevious() {
                    onMediaActionListener?.invoke("previous", null)
                }

                override fun onSeekTo(pos: Long) {
                    onMediaActionListener?.invoke("seekTo", pos)
                }

                override fun onStop() {
                    onMediaActionListener?.invoke("stop", null)
                    stopForegroundAndSelf()
                }
            })
            isActive = true
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_PLAY -> onMediaActionListener?.invoke("play", null)
            ACTION_PAUSE -> onMediaActionListener?.invoke("pause", null)
            ACTION_PREVIOUS -> onMediaActionListener?.invoke("previous", null)
            ACTION_NEXT -> onMediaActionListener?.invoke("next", null)
            ACTION_CLOSE, ACTION_STOP_SERVICE -> {
                onMediaActionListener?.invoke("stop", null)
                stopForegroundAndSelf()
            }
            ACTION_UPDATE, null -> {
                if (intent != null) {
                    currentTitle = intent.getStringExtra(EXTRA_TITLE) ?: currentTitle
                    currentSubtitle = intent.getStringExtra(EXTRA_SUBTITLE) ?: currentSubtitle
                    currentIsPlaying = intent.getBooleanExtra(EXTRA_IS_PLAYING, currentIsPlaying)
                    currentPositionMs = intent.getLongExtra(EXTRA_POSITION_MS, currentPositionMs)
                    currentDurationMs = intent.getLongExtra(EXTRA_DURATION_MS, currentDurationMs)
                    currentSpeed = intent.getFloatExtra(EXTRA_SPEED, currentSpeed)
                }
                updateSessionAndNotification()
            }
        }
        return START_NOT_STICKY
    }

    private fun updateSessionAndNotification() {
        val session = mediaSession ?: return
        val metadata = MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, currentTitle)
            .putString(MediaMetadata.METADATA_KEY_ARTIST, currentSubtitle)
            .putLong(MediaMetadata.METADATA_KEY_DURATION, currentDurationMs.coerceAtLeast(0L))
            .build()
        session.setMetadata(metadata)

        val stateCode = if (currentIsPlaying) {
            PlaybackState.STATE_PLAYING
        } else {
            PlaybackState.STATE_PAUSED
        }
        val actions = PlaybackState.ACTION_PLAY or
            PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or
            PlaybackState.ACTION_SKIP_TO_NEXT or
            PlaybackState.ACTION_SKIP_TO_PREVIOUS or
            PlaybackState.ACTION_SEEK_TO or
            PlaybackState.ACTION_STOP
        val playbackState = PlaybackState.Builder()
            .setActions(actions)
            .setState(
                stateCode,
                currentPositionMs.coerceAtLeast(0L),
                if (currentIsPlaying) currentSpeed else 0f
            )
            .build()
        session.setPlaybackState(playbackState)

        val notification = buildNotification(session)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun buildNotification(session: MediaSession): Notification {
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)?.apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentIntent = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val prevPending = servicePendingIntent(ACTION_PREVIOUS, 1)
        val playPauseAction = if (currentIsPlaying) ACTION_PAUSE else ACTION_PLAY
        val playPauseIcon = if (currentIsPlaying) {
            android.R.drawable.ic_media_pause
        } else {
            android.R.drawable.ic_media_play
        }
        val playPauseTitle = if (currentIsPlaying) "Tạm dừng" else "Phát"
        val playPausePending = servicePendingIntent(playPauseAction, 2)
        val nextPending = servicePendingIntent(ACTION_NEXT, 3)

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        return builder
            .setContentTitle(currentTitle)
            .setContentText(currentSubtitle.ifBlank { "Đang phát trên Claw Media" })
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentIntent(contentIntent)
            .setOngoing(currentIsPlaying)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_media_previous,
                    "Tập trước",
                    prevPending
                ).build()
            )
            .addAction(
                Notification.Action.Builder(
                    playPauseIcon,
                    playPauseTitle,
                    playPausePending
                ).build()
            )
            .addAction(
                Notification.Action.Builder(
                    android.R.drawable.ic_media_next,
                    "Tập tiếp",
                    nextPending
                ).build()
            )
            .setStyle(
                Notification.MediaStyle()
                    .setMediaSession(session.sessionToken)
                    .setShowActionsInCompactView(0, 1, 2)
            )
            .build()
    }

    private fun servicePendingIntent(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(this, MediaPlaybackService::class.java).apply {
            this.action = action
        }
        return PendingIntent.getService(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        val existing = manager.getNotificationChannel(CHANNEL_ID)
        if (existing != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Điều khiển phát media",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Hiển thị điều khiển phát video/âm thanh ở màn hình khóa và thanh thông báo."
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun stopForegroundAndSelf() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    override fun onDestroy() {
        mediaSession?.isActive = false
        mediaSession?.release()
        mediaSession = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
