package dev.koolaid.macrotracker.rewrite

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.File
import java.nio.file.Files
import java.nio.file.NoSuchFileException
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import java.nio.file.StandardCopyOption.REPLACE_EXISTING
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

data class AccountSession(val server: String, val accountId: String, val token: String) {
    override fun toString() = "AccountSession(redacted)"
}

class SessionVault internal constructor(private val file: File, private val key: (Boolean) -> SecretKey) {
    constructor(context: Context) : this(
        File(checkNotNull(context.noBackupFilesDir), "account-session.v1"), ::sessionKey
    )

    fun read(): AccountSession? = synchronized(lock) {
        val bytes = try {
            Files.readAllBytes(file.toPath())
        } catch (_: NoSuchFileException) {
            return null
        }
        check(bytes.size >= 12 + 16)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(false), GCMParameterSpec(128, bytes, 0, 12))
        val input = DataInputStream(cipher.doFinal(bytes, 12, bytes.size - 12).inputStream())
        AccountSession(input.readUTF(), input.readUTF(), input.readUTF()).also { validate(it) }
    }

    // Encrypt the origin, account and bearer together so none can be substituted independently.
    fun save(session: AccountSession) = synchronized(lock) {
        validate(session)
        val bytes = ByteArrayOutputStream()
        DataOutputStream(bytes).use {
            it.writeUTF(session.server)
            it.writeUTF(session.accountId)
            it.writeUTF(session.token)
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key(true))
        val iv = cipher.iv
        check(iv.size == 12)
        val encrypted = iv + cipher.doFinal(bytes.toByteArray())
        val temp = File(file.parentFile, file.name + ".tmp")
        try {
            temp.outputStream().use {
                it.write(encrypted)
                it.fd.sync()
            }
            Files.move(temp.toPath(), file.toPath(), ATOMIC_MOVE, REPLACE_EXISTING)
        } finally {
            Files.deleteIfExists(temp.toPath())
        }
        Unit
    }

    fun clear() = synchronized(lock) {
        Files.deleteIfExists(File(file.parentFile, file.name + ".tmp").toPath())
        Files.deleteIfExists(file.toPath())
        Unit
    }

    private fun validate(session: AccountSession) {
        require(AccountApi(session.server).server == session.server)
        require(session.accountId.isNotBlank() && session.token.isNotEmpty() && session.token.all { it in '!'..'~' })
    }

    private companion object {
        val lock = Any()
    }
}

private fun sessionKey(create: Boolean): SecretKey {
    val alias = "account-session.v1"
    val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    val existing = store.getKey(alias, null)
    if (existing != null) return existing as SecretKey
    check(create && !store.containsAlias(alias))
    val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
    generator.init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
        .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
        .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
        .setKeySize(256)
        .build())
    return generator.generateKey()
}
