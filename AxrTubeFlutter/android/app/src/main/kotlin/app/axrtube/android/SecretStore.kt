package app.axrtube.android

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.GeneralSecurityException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Ключ входа на диске зашифрован. Чем шифровать, знает только защищённое хранилище телефона. */
class SecretStore(context: Context) {
    private val file = context.getSharedPreferences("secrets", Context.MODE_PRIVATE)

    fun read(name: String): String? {
        val saved = file.getString(name, null) ?: return null
        return try {
            val (start, body) = saved.split(":").map { Base64.decode(it, Base64.NO_WRAP) }
            val cipher = Cipher.getInstance(CIPHER)
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, start))
            String(cipher.doFinal(body), Charsets.UTF_8)
        } catch (_: GeneralSecurityException) {
            // Данные перенесены с другого телефона: здесь их не открыть, нужен новый вход.
            file.edit().remove(name).apply()
            null
        }
    }

    /** `null` стирает запись. Возвращает, удалось ли сохранить. */
    fun write(name: String, value: String?): Boolean {
        if (value == null) return file.edit().remove(name).commit()
        val cipher = Cipher.getInstance(CIPHER)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val body = cipher.doFinal(value.toByteArray(Charsets.UTF_8))
        val saved = listOf(cipher.iv, body).joinToString(":") { Base64.encodeToString(it, Base64.NO_WRAP) }
        return file.edit().putString(name, saved).commit()
    }

    private fun key(): SecretKey {
        val store = KeyStore.getInstance(STORE).apply { load(null) }
        (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE)
        generator.init(
            KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .build(),
        )
        return generator.generateKey()
    }

    private companion object {
        const val STORE = "AndroidKeyStore"
        const val ALIAS = "axrtube"
        const val CIPHER = "AES/GCM/NoPadding"
    }
}
