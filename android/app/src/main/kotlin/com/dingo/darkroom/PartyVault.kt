package com.dingo.darkroom

import android.content.Context
import com.google.android.gms.auth.blockstore.Blockstore
import com.google.android.gms.auth.blockstore.DeleteBytesRequest
import com.google.android.gms.auth.blockstore.RetrieveBytesRequest
import com.google.android.gms.auth.blockstore.StoreBytesData

// Party Roll's keepsakes (lib/features/party/application/party_vault.dart):
// the phone's secret key, an invite waiting to be opened, the events joined.
//
// Two copies. A small preferences file of their own, which Android's backup
// keeps (res/xml/backup_rules.xml, data_extraction_rules.xml), and for the
// key and the invite also Google Block Store, made for exactly this: it
// survives a reinstall and moves to a new phone with Google's restore, end
// to end encrypted where the phone supports it.
object PartyVault {
    private const val FILE = "darkroom_party"
    private val names = setOf("key", "invite", "events")
    private val inBlockStore = setOf("key", "invite")

    private fun blockKey(name: String) = "darkroom_party_$name"

    fun isName(name: String?) = name != null && names.contains(name)

    /// The saved value: the preferences copy, else Block Store's (which is
    /// then copied back).
    fun read(context: Context, name: String, done: (String?) -> Unit) {
        val prefs = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
        val local = prefs.getString(name, null)
        if (local != null || !inBlockStore.contains(name)) {
            done(local)
            return
        }
        try {
            val request = RetrieveBytesRequest.Builder().setKeys(listOf(blockKey(name))).build()
            Blockstore.getClient(context).retrieveBytes(request)
                .addOnSuccessListener { response ->
                    val bytes = response.blockstoreDataMap[blockKey(name)]?.bytes
                    val value = bytes?.toString(Charsets.UTF_8)
                    if (value != null) prefs.edit().putString(name, value).apply()
                    done(value)
                }
                .addOnFailureListener { done(null) }
        } catch (e: Exception) {
            done(null)
        }
    }

    /// Saves [value] in both places (null removes it).
    fun write(context: Context, name: String, value: String?) {
        val prefs = context.getSharedPreferences(FILE, Context.MODE_PRIVATE).edit()
        if (value == null) prefs.remove(name) else prefs.putString(name, value)
        prefs.commit()
        try {
            android.app.backup.BackupManager(context).dataChanged()
        } catch (e: Exception) {
            // (no backup service)
        }
        if (!inBlockStore.contains(name)) return
        try {
            val client = Blockstore.getClient(context)
            if (value == null) {
                client.deleteBytes(DeleteBytesRequest.Builder().setKeys(listOf(blockKey(name))).build())
            } else {
                val data = StoreBytesData.Builder()
                    .setKey(blockKey(name))
                    .setBytes(value.toByteArray(Charsets.UTF_8))
                    .setShouldBackupToCloud(true)
                    .build()
                client.storeBytes(data)
            }
        } catch (e: Exception) {
            // (no Google Play services: the preferences copy stands)
        }
    }
}
