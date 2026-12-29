package dev.koolaid.macrotracker.rewrite

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

// Only ciphertext lives in private preferences. Neither key is part of diary JSON.
class UsdaKey(context:Context){
    private val prefs=context.getSharedPreferences("usda",Context.MODE_PRIVATE)
    private val alias="macrotracker.usda.v1"
    private fun cipher(mode:Int):Cipher{
        val store=KeyStore.getInstance("AndroidKeyStore").apply{load(null)}
        val key=store.getKey(alias,null) as? SecretKey ?: run {
            check(mode==Cipher.ENCRYPT_MODE)
            val generator=KeyGenerator.getInstance("AES","AndroidKeyStore")
            generator.init(KeyGenParameterSpec.Builder(alias,KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes("GCM").setEncryptionPaddings("NoPadding").build())
            generator.generateKey()
        }
        return Cipher.getInstance("AES/GCM/NoPadding").apply{
            if(mode==Cipher.ENCRYPT_MODE)init(mode,key)
            else init(mode,key,GCMParameterSpec(128,decode("iv")))
        }
    }
    private fun decode(name:String)=Base64.decode(requireNotNull(prefs.getString(name,null)),Base64.NO_WRAP)
    fun hasSavedKey()=prefs.contains("value") || prefs.contains("iv")
    @Synchronized fun read():String=if(!hasSavedKey()) "" else cipher(Cipher.DECRYPT_MODE).doFinal(decode("value")).decodeToString()
    @Synchronized fun save(value:String){
        require(value.isNotBlank())
        val c=cipher(Cipher.ENCRYPT_MODE)
        val encrypted=c.doFinal(value.toByteArray())
        check(prefs.edit().putString("iv",Base64.encodeToString(c.iv,Base64.NO_WRAP))
            .putString("value",Base64.encodeToString(encrypted,Base64.NO_WRAP)).commit())
        check(read()==value)
    }
    @Synchronized fun remove(){check(prefs.edit().clear().commit())}
}
