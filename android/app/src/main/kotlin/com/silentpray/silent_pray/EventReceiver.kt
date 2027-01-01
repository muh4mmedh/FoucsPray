package com.silentpray.silent_pray

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.util.Log
import java.util.concurrent.Executors

/** The notification button, restart and app update. */
class EventReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pending = goAsync()
        val app = context.applicationContext
        // One thread, so events are handled in the order they arrive.
        worker.execute {
            try {
                synchronized(Store.lock) { handle(app, intent) }
            } catch (e: Exception) {
                Log.w("SilentPray", "Event not handled", e)
            } finally {
                pending.finish()
            }
        }
    }

    private fun handle(context: Context, intent: Intent) {
        val store = Store(context)
        val sound = Sound(context, store)
        when (intent.action) {
            RESTORE -> sound.run(store.visit.turnSoundBackOn())
            GO_QUIET -> {
                val (next, action) = store.presence.goQuiet()
                sound.apply(next, action)
            }
            NOT_HERE -> {
                intent.getStringExtra(PLACE)?.let { store.notHere += it }
                sound.apply(store.presence.copy(reminded = null), Action.NONE)
            }
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> {
                // The notification is gone after a restart, while the phone may still be quiet.
                sound.refreshNotification()
                if (store.places.isNotEmpty()) WatchService.start(context)
            }
        }
    }

    companion object {
        const val RESTORE = "com.silentpray.silent_pray.RESTORE"
        const val GO_QUIET = "com.silentpray.silent_pray.GO_QUIET"
        const val NOT_HERE = "com.silentpray.silent_pray.NOT_HERE"
        const val PLACE = "place"
        private val worker = Executors.newSingleThreadExecutor()
    }
}
