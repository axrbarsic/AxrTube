package app.axrtube.android.parcel

import java.math.BigInteger
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.interfaces.ECPublicKey
import java.security.spec.ECGenParameterSpec
import java.security.spec.ECPoint
import java.security.spec.ECPublicKeySpec
import java.nio.ByteBuffer
import javax.crypto.Cipher
import javax.crypto.KeyAgreement
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/** Разговор слышат только свои: ключ выводится из общего аккаунта и сам по сети не идёт. */
class Secret(word: String) {
    val key = hkdf(word.toByteArray(), "axrtube".toByteArray(), "courier 2")

    /** По этой метке свои узнают друг друга в списке сети, а посторонним она ничего не говорит. */
    fun tag(id: String) = hmac(key, id.toByteArray()).copyOf(12).hex()

    /** Короткая записка вне разговора: пароль сети по открытому Bluetooth. */
    fun wrap(text: String): ByteArray = Cipher.getInstance("AES/GCM/NoPadding").run {
        init(Cipher.ENCRYPT_MODE, SecretKeySpec(key, "AES"))
        iv + doFinal(text.toByteArray())
    }

    fun unwrap(data: ByteArray): String = Cipher.getInstance("AES/GCM/NoPadding").run {
        init(Cipher.DECRYPT_MODE, SecretKeySpec(key, "AES"), GCMParameterSpec(Seal.TAG * 8, data, 0, 12))
        String(doFinal(data, 12, data.size - 12))
    }

    companion object {
        fun hmac(key: ByteArray, data: ByteArray): ByteArray =
            Mac.getInstance("HmacSHA256").apply { init(SecretKeySpec(key, "HmacSHA256")) }.doFinal(data)

        /** HKDF-SHA256; длиннее 32 байт ключи не нужны. */
        fun hkdf(word: ByteArray, salt: ByteArray, info: String) = hmac(hmac(salt, word), info.toByteArray() + 1)
    }
}

/** Наш одноразовый ключ и приветствие с ним: «AXR2» и открытый ключ P-256. */
class Greeting {
    private val pair = KeyPairGenerator.getInstance("EC").apply { initialize(ECGenParameterSpec("secp256r1")) }.generateKeyPair()
    private val open = pair.public as ECPublicKey
    val text = SIGN + 4 + open.w.affineX.wide() + open.w.affineY.wide()

    /** Ключ аккаунта подмешивается к общему: записанный разговор не прочесть и потом, а чужой не прочтёт и первого слова. */
    fun meet(other: ByteArray, isCaller: Boolean, secret: Secret): Seal? {
        if (other.size != SIZE || !other.copyOf(4).contentEquals(SIGN) || other[4] != 4.toByte() || other.contentEquals(text)) return null
        val shared = runCatching {
            val point = ECPoint(BigInteger(1, other.copyOfRange(5, 37)), BigInteger(1, other.copyOfRange(37, 69)))
            val theirs = KeyFactory.getInstance("EC").generatePublic(ECPublicKeySpec(point, open.params))
            KeyAgreement.getInstance("ECDH").run {
                init(pair.private)
                doPhase(theirs, true)
                generateSecret()
            }
        }.getOrNull() ?: return null
        val word = shared + secret.key
        val salt = if (isCaller) text + other else other + text
        val caller = Secret.hkdf(word, salt, "courier caller")
        val called = Secret.hkdf(word, salt, "courier called")
        return if (isCaller) Seal(caller, called) else Seal(called, caller)
    }

    private fun BigInteger.wide(): ByteArray {
        val bytes = toByteArray().takeLast(32)
        return ByteArray(32 - bytes.size) + bytes
    }

    companion object {
        val SIGN = "AXR2".toByteArray()
        const val SIZE = 69
    }
}

/** Шифр одного разговора, у каждого направления свой ключ. */
class Seal(ours: ByteArray, theirs: ByteArray) {
    private val ours = SecretKeySpec(ours, "AES")
    private val theirs = SecretKeySpec(theirs, "AES")
    private val shut = Cipher.getInstance("AES/GCM/NoPadding")
    private val open = Cipher.getInstance("AES/GCM/NoPadding")
    private var said = 0L
    private var heard = 0L

    /** Номер записи и есть её неповторимая часть: пропустить, повторить или переставить записи незаметно нельзя. */
    private fun number(count: Long) = GCMParameterSpec(TAG * 8, ByteBuffer.allocate(12).putInt(0).putLong(count).array())

    fun seal(data: ByteArray, from: Int, count: Int): ByteArray {
        shut.init(Cipher.ENCRYPT_MODE, ours, number(said++))
        return shut.doFinal(data, from, count)
    }

    fun open(record: ByteArray): ByteArray {
        open.init(Cipher.DECRYPT_MODE, theirs, number(heard++))
        return open.doFinal(record)
    }

    companion object {
        const val TAG = 16

        /** Самая большая запись; к ней прибавляется подпись. */
        const val MOST = 1 shl 20
    }
}
