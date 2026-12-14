package com.qianjiang.qianjiang_510k

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import java.io.File
import java.security.KeyStore
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

// Each installation owns a separate signing seed. Only public binding
// material can cross the app boundary, never the seed or wrapping key.
class PhoneIssuer(private val context: Context) {
    private val alias = "qj510k.phone.v1"
    private val file = AtomicFile(File(context.noBackupFilesDir, "phone-key-v1"))
    private val prefs = context.getSharedPreferences("phone-binding", Context.MODE_PRIVATE)

    init {
        check(context.packageName == "com.qianjiang.qianjiang_510k")
    }

    fun seed(): ByteArray {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        if (file.baseFile.exists()) {
            val raw = file.readFully()
            check(raw.size == 60)
            cipher.init(Cipher.DECRYPT_MODE, store.getKey(alias, null), GCMParameterSpec(128, raw, 0, 12))
            return cipher.doFinal(raw, 12, raw.size - 12)
        }
        val key = store.getKey(alias, null) as? SecretKey ?: KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore"
        ).apply {
            init(KeyGenParameterSpec.Builder(alias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        }.generateKey()
        val bytes = ByteArray(32).also { SecureRandom().nextBytes(it) }
        cipher.init(Cipher.ENCRYPT_MODE, key)
        val encrypted = cipher.doFinal(bytes)
        check(cipher.iv.size == 12)
        val out = file.startWrite()
        try {
            out.write(cipher.iv + encrypted)
            file.finishWrite(out)
        } catch (e: Exception) {
            file.failWrite(out)
            throw e
        }
        return bytes
    }

    fun binding(request: String): String? {
        prefs.getString("certificate", null)?.let {
            if (it.startsWith("QJC1." + request.removePrefix("QJD1.") + ".")) return it
        }
        // Optional USB provisioning. The same signed certificate is required
        // as for manual pasting. Storage unavailability must not block the UI.
        return runCatching {
            val dir = context.getExternalFilesDir(null) ?: return null
            File(dir, "phone-request.txt").writeText(request)
            val cert = File(dir, "phone-certificate.txt")
            if (cert.length() in 1L..256L) cert.readText() else null
        }.getOrNull()
    }

    fun save(value: String) {
        if (prefs.getString("certificate", null) != value) {
            check(prefs.edit().putString("certificate", value).commit())
        }
    }
}
