package com.dingo.darkroom

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

// The "Darkroom" tile in the Quick Settings shade: one tap opens the camera
// (after unlocking, from the lock screen). Its icon is the app icon picked
// (the rabbit, faceless unless the original, or the camera: Looks.kt), the
// same glyph as the notifications.
class DarkroomTile : TileService() {
    override fun onStartListening() {
        super.onStartListening()
        val tile = qsTile ?: return
        tile.icon = Icon.createWithResource(this, glyph(Looks.current(this)))
        tile.label = getString(R.string.tile_label)
        tile.state = Tile.STATE_INACTIVE
        tile.updateTile()
    }

    override fun onClick() {
        super.onClick()
        if (isLocked) unlockAndRun { open() } else open()
    }

    @SuppressLint("StartActivityAndCollapseDeprecated")
    private fun open() {
        val intent = (packageManager.getLaunchIntentForPackage(packageName) ?: return)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (Build.VERSION.SDK_INT >= 34) {
            startActivityAndCollapse(
                PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT),
            )
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(intent)
        }
    }

    private fun glyph(look: String) = when (look) {
        "eyeless" -> R.drawable.ic_stat_eyeless
        "instant" -> R.drawable.ic_stat_instant
        "lens" -> R.drawable.ic_stat_lens
        else -> R.drawable.ic_stat_darkroom
    }
}
