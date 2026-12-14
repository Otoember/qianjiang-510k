package com.qianjiang.qianjiang_510k

import android.content.Context
import android.os.SystemClock
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import java.io.File
import java.io.FileNotFoundException
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.KeyGenerator
import javax.crypto.Mac
import javax.crypto.SecretKey

// The per-installation key authenticates both the pending challenge and the
// activated lease. Neither the key nor the record participates in backups.
class HostVault(private val context: Context) {
    private val file = AtomicFile(File(context.noBackupFilesDir, "host-v1"))
    private val key by lazy {
        val alias = "qj510k.host.v1"
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        store.getKey(alias, null) as? SecretKey ?: KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_HMAC_SHA256, "AndroidKeyStore"
        ).apply {
            init(KeyGenParameterSpec.Builder(alias,
                KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY).build())
        }.generateKey()
    }

    private fun tag(bytes: ByteArray) =
        Mac.getInstance("HmacSHA256").apply { init(key) }.doFinal(bytes)

    fun clock(): List<Long> {
        val boot = Settings.Global.getInt(context.contentResolver, Settings.Global.BOOT_COUNT)
        check(boot >= 0)
        return listOf(boot.toLong(), SystemClock.elapsedRealtime())
    }

    fun read(): String? {
        val raw = try { file.readFully() } catch (_: FileNotFoundException) { return null }
        if (raw.size !in 33..4096) return null
        val bytes = raw.copyOfRange(32, raw.size)
        if (!MessageDigest.isEqual(tag(bytes), raw.copyOfRange(0, 32))) return null
        return bytes.toString(Charsets.UTF_8)
    }

    fun write(value: String) {
        val bytes = value.toByteArray()
        val signed = tag(bytes) + bytes
        val stream = file.startWrite()
        try {
            stream.write(signed)
            file.finishWrite(stream)
        } catch (error: Exception) {
            file.failWrite(stream)
            throw error
        }
        check(read() == value)
    }
}
