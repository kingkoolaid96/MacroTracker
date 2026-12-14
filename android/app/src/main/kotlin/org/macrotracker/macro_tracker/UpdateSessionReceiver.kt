package org.macrotracker.macro_tracker

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Old pending session callbacks may still arrive after an app upgrade. Ignore them. */
class UpdateSessionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = Unit
}
