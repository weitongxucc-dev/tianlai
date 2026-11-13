package app.yanzhen.tianlai

import android.content.Context
import android.util.Base64
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class AiConfigBridge(context: Context) {
    private val preferences = context.getSharedPreferences("ai_config", Context.MODE_PRIVATE)
    private val alias = "tianlai_ai_config_key"

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "read" -> result.success(mapOf(
                    "minimaxApiKey" to decrypt(preferences.getString("minimax", null)),
                    "deepseekApiKey" to decrypt(preferences.getString("deepseek", null)),
                ))
                "save" -> {
                    val editor = preferences.edit()
                    call.argument<String>("minimaxApiKey")?.trim()?.takeIf { it.isNotEmpty() }?.let {
                        editor.putString("minimax", encrypt(it))
                    }
                    call.argument<String>("deepseekApiKey")?.trim()?.takeIf { it.isNotEmpty() }?.let {
                        editor.putString("deepseek", encrypt(it))
                    }
                    check(editor.commit()) { "AI 配置未能保存" }
                    result.success(true)
                }
                "clear" -> {
                    check(preferences.edit().clear().commit()) { "AI 配置未能清除" }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        } catch (failure: Exception) {
            result.error("ai_config", failure.message ?: "AI 配置不可用", null)
        }
    }

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = store.getKey(alias, null)
        if (existing is SecretKey) return existing
        val generator = KeyGenerator.getInstance("AES", "AndroidKeyStore")
        generator.init(
            android.security.keystore.KeyGenParameterSpec.Builder(
                alias,
                android.security.keystore.KeyProperties.PURPOSE_ENCRYPT or
                    android.security.keystore.KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(android.security.keystore.KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(android.security.keystore.KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true)
                .build(),
        )
        return generator.generateKey()
    }

    private fun encrypt(value: String): String {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val iv = cipher.iv
        val bytes = cipher.doFinal(value.toByteArray(StandardCharsets.UTF_8))
        return Base64.encodeToString(iv + bytes, Base64.NO_WRAP)
    }

    private fun decrypt(value: String?): String? {
        if (value.isNullOrEmpty()) return null
        val encoded = Base64.decode(value, Base64.NO_WRAP)
        check(encoded.size > 12) { "AI 配置密文无效" }
        val iv = encoded.copyOfRange(0, 12)
        val bytes = encoded.copyOfRange(12, encoded.size)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, iv))
        return String(cipher.doFinal(bytes), StandardCharsets.UTF_8)
    }
}
