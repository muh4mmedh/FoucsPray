package com.silentpray.silent_pray

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.media.AudioManager
import android.os.Build

/** Carries out a visit step: changes the sound and keeps the notification right. */
class Sound(private val context: Context, private val store: Store) {
    private val audio = context.getSystemService(AudioManager::class.java)
    private val notifications = context.getSystemService(NotificationManager::class.java)

    fun run(step: Pair<Visit, Action>) {
        store.visit = step.first
        when (step.second) {
            Action.QUIET -> quiet()
            Action.RESTORE -> restore()
            Action.NONE -> {}
        }
        refreshNotification()
    }

    /** The user picked another mode: during a visit, undo the old one and apply the new one. */
    fun changeMode(mode: String) {
        val changed = mode != store.mode
        store.mode = mode
        val visit = store.visit
        if (visit.inside.isEmpty() || visit.dismissed) return
        // Also upgrades the vibrate fallback once Do Not Disturb access has been given.
        if (!changed && !(visit.quieted && effectiveMode() != store.appliedMode)) return
        if (visit.quieted) {
            restore()
            store.visit = visit.copy(quieted = false)
        }
        quiet()
        refreshNotification()
    }

    private fun effectiveMode() =
        if (store.mode != "vibrate" && !notifications.isNotificationPolicyAccessGranted) "vibrate" else store.mode

    private fun read() = SoundState(audio.ringerMode, notifications.currentInterruptionFilter)

    private fun quiet() {
        val mode = effectiveMode()
        val before = read()
        val target = soundToApply(mode, before) ?: return
        if (mode == "dnd") setFilter(target.filter) else setRinger(target.ringer)
        // Read back: Android may refuse, or turn Do Not Disturb on along with silent.
        val applied = read()
        if (applied == before) return
        store.saveChange(mode, before, applied)
        store.visit = store.visit.copy(quieted = true)
    }

    private fun restore() {
        val mode = store.appliedMode
        val target = soundToRestore(mode, store.before, read(), store.applied)
        if (target == null) {
            // From Android 15 this only ends the app's own rule, so it cannot undo the user's choice.
            if (mode == "dnd" && Build.VERSION.SDK_INT >= 35) setFilter(FILTER_ALL)
        } else if (mode == "dnd") {
            setFilter(target.filter)
        } else {
            // Silent may have switched Do Not Disturb on, so put both back.
            setFilter(target.filter)
            setRinger(target.ringer)
            setFilter(target.filter)
        }
    }

    // Android throws SecurityException when Do Not Disturb access is missing or was removed.
    private fun setRinger(ringer: Int) {
        try {
            audio.ringerMode = ringer
        } catch (_: SecurityException) {
        }
    }

    private fun setFilter(filter: Int) {
        if (notifications.isNotificationPolicyAccessGranted && notifications.currentInterruptionFilter != filter) {
            notifications.setInterruptionFilter(filter)
        }
    }

    /** The one notification: the watching service's, and also up while a visit is quiet. */
    fun refreshNotification() {
        if (store.visit.quieted || WatchService.running) {
            // Without the notification permission Android drops this silently.
            notifications.notify(ID, notification())
        } else {
            notifications.cancel(ID)
        }
    }

    fun notification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            notifications.createNotificationChannel(
                NotificationChannel(CHANNEL, "Quiet at places of worship", NotificationManager.IMPORTANCE_LOW),
            )
            Notification.Builder(context, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setPriority(Notification.PRIORITY_LOW)
        }
        builder.setSmallIcon(R.drawable.ic_quiet)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
        context.packageManager.getLaunchIntentForPackage(context.packageName)?.let {
            builder.setContentIntent(PendingIntent.getActivity(context, 0, it, PendingIntent.FLAG_IMMUTABLE))
        }
        val visit = store.visit
        if (!visit.quieted) {
            return builder.setContentTitle("Silent Pray is on")
                .setContentText("Your phone goes quiet when you arrive.")
                .build()
        }
        val name = store.places.firstOrNull { it.id in visit.inside }?.name.orEmpty()
        val state = when (store.appliedMode) {
            "dnd" -> "Do Not Disturb on"
            "silent" -> "On silent"
            else -> "On vibrate"
        }
        builder.setContentTitle(if (name.isEmpty()) state else "$state at $name")
        if (store.appliedMode != store.mode) {
            val wanted = if (store.mode == "dnd") "Do Not Disturb" else "silent"
            val text = "Allow Do Not Disturb access in the app to use $wanted."
            builder.setContentText(text).setStyle(Notification.BigTextStyle().bigText(text))
        }
        val restore = PendingIntent.getBroadcast(
            context,
            0,
            Intent(context, EventReceiver::class.java).setAction(EventReceiver.RESTORE),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return builder.addAction(
            Notification.Action.Builder(
                Icon.createWithResource(context, R.drawable.ic_quiet),
                "Turn sound back on",
                restore,
            ).build(),
        ).build()
    }

    companion object {
        private const val CHANNEL = "quiet"
        const val ID = 1
    }
}
