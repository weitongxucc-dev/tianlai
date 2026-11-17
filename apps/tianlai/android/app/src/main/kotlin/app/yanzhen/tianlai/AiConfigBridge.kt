package app.yanzhen.tianlai

import android.content.Context
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class AiConfigBridge(context: Context) {
    private val preferences = context.getSharedPreferences("ai_config", Context.MODE_PRIVATE)
    private val alias = "tianlai_ai_config_key"

    // 接口地址与模型名不是凭据，明文保存；凭据仍走 Keystore。
    private val plainKeys = listOf(
        "minimaxBaseUrl",
        "deepseekBaseUrl",
        "transcriptionEndpoint",
        "transcriptionModel",
        "minimaxPolishModel",
        "deepseekPolishModel",
        "ttsModel",
    )

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "read" -> {
                    val values = mutableMapOf<String, Any?>(
                        "minimaxApiKey" to KeystoreCrypto.decrypt(alias, preferences.getString("minimax", null)),
                        "minimaxCloneApiKey" to KeystoreCrypto.decrypt(alias, preferences.getString("minimaxClone", null)),
                        "deepseekApiKey" to KeystoreCrypto.decrypt(alias, preferences.getString("deepseek", null)),
                    )
                    for (name in plainKeys) values[name] = preferences.getString(name, null)
                    result.success(values)
                }
                "save" -> {
                    val editor = preferences.edit()
                    call.argument<String>("minimaxApiKey")?.trim()?.takeIf { it.isNotEmpty() }?.let {
                        editor.putString("minimax", KeystoreCrypto.encrypt(alias, it))
                    }
                    call.argument<String>("minimaxCloneApiKey")?.trim()?.takeIf { it.isNotEmpty() }?.let {
                        editor.putString("minimaxClone", KeystoreCrypto.encrypt(alias, it))
                    }
                    call.argument<String>("deepseekApiKey")?.trim()?.takeIf { it.isNotEmpty() }?.let {
                        editor.putString("deepseek", KeystoreCrypto.encrypt(alias, it))
                    }
                    for (name in plainKeys) {
                        val value = call.argument<String>(name) ?: continue
                        val trimmed = value.trim()
                        // 空串表示恢复默认，移除存储项。
                        if (trimmed.isEmpty()) editor.remove(name) else editor.putString(name, trimmed)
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
}
